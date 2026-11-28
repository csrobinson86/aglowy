require "test_helper"

# When the study guide is made (docs/design/study-guide.md, The weekly job; Trap 6). Monday 16 November 2026 at 3:15am
# UTC. Hannah (head in home, adult in parents) has accepted the AI terms and turned her study guide on; everyone is in
# UTC unless a test moves them. The provider answers each request through WebMock with its group's recorded reply, so a
# fresh week is three requests: no test calls a provider.
class StudyGuide::PrepareJobTest < ActiveJob::TestCase
  PROVIDER = "https://api.anthropic.com/v1/messages".freeze
  WEEK = Date.new(2026, 11, 16)
  MONDAY = Time.utc(2026, 11, 16, 3, 15)
  STEPS = StudyGuide::Part::STEPS.keys

  setup do
    @head = users(:head)
    turn_on(@head)
  end

  test "prepares a person with it on at 3am their time" do
    stub_provider

    travel_to(MONDAY) { prepare_due_people }

    assert_equal STEPS, guide(@head).parts.map(&:step)
    assert_equal @head, guide(@head).chat.user
    assert_empty StudyGuide::Preparation.all
  end

  test "none at another hour" do
    stub_provider

    travel_to(MONDAY - 1.hour) { prepare_due_people }
    travel_to(MONDAY + 1.hour) { prepare_due_people }

    assert_not_requested :post, PROVIDER
    assert_nil guide(@head)
  end

  test "skips a person with no head or adult membership left, and prepares them again once they're an adult somewhere" do
    @head.memberships.update_all(active: false)
    stub_provider

    travel_to(MONDAY) { prepare_due_people }

    assert_not_requested :post, PROVIDER
    assert @head.reload.study_guide_on?, "the setting is kept"

    @head.memberships.find_by!(household: households(:parents)).update_column(:active, true)

    travel_to(MONDAY + 1.day) { prepare_due_people }

    assert_requested :post, PROVIDER, times: 3
    assert_equal STEPS, guide(@head).parts.map(&:step)
  end

  test "a child somewhere and nothing more is skipped too" do
    eli = users(:eli)
    turn_on(eli)
    stub_provider

    travel_to(MONDAY) { prepare_due_people }

    assert_requested :post, PROVIDER, times: 3
    assert_nil guide(eli)
  end

  test "a person behind UTC gets theirs at 3am on their own Monday" do
    @head.update!(time_zone: "Eastern Time (US & Canada)")
    stub_provider

    # 3:15am UTC is 10:15pm on Sunday in New York: not their hour, and still last week there.
    travel_to(MONDAY) { prepare_due_people }
    assert_not_requested :post, PROVIDER

    # 8:15am UTC is 3:15am on Monday there.
    travel_to(MONDAY + 5.hours) { prepare_due_people }
    assert_requested :post, PROVIDER, times: 3
    assert_equal [ WEEK ], @head.study_guides.where.not(id: study_guides(:head_nov_9)).pluck(:week_of)
  end

  test "a person whose own zone is unset goes by their oldest active household's" do
    households(:home).update!(time_zone: "Auckland")
    stub_provider

    # Sunday 2:15pm UTC is 3:15am on Monday the 16th in Auckland.
    travel_to(Time.utc(2026, 11, 15, 14, 15)) { prepare_due_people }

    assert_equal STEPS, guide(@head).parts.map(&:step)
  end

  test "tries again for a week missing parts, asking only for those" do
    week = StudyGuide.create!(user: @head, week_of: WEEK)
    STEPS.first(7).each { week.parts.create!(step: it, content: valid_study_guide_content(it)) }
    stub_provider

    # Tuesday's 3am hour, the day after Monday's try.
    travel_to(MONDAY + 1.day) { prepare_due_people }

    assert_requested(:post, PROVIDER, times: 1) { |request| request.body.include?("weekend_overview, watchtower_study") }
    assert_equal STEPS, week.reload.parts.map(&:step)
  end

  test "skips one with every part, and one with it off" do
    week = StudyGuide.create!(user: @head, week_of: WEEK)
    STEPS.each { week.parts.create!(step: it, content: valid_study_guide_content(it)) }
    spouse = users(:spouse)
    spouse.accept_ai_terms(understood: "1")
    stub_provider

    travel_to(MONDAY) { prepare_due_people }

    assert_not_requested :post, PROVIDER
    assert_not spouse.study_guide_on?
    assert_nil guide(spouse)
  end

  test "never after the week ends in the person's time zone" do
    week = StudyGuide.create!(user: @head, week_of: WEEK)
    week.parts.create!(step: "talk", content: valid_study_guide_content("talk"))
    stub_provider

    # The next Monday's 3am hour: the week of the 16th is over, so it's next week that's asked for.
    travel_to(MONDAY + 7.days) { prepare_due_people }

    assert_equal %w[ talk ], week.reload.parts.map(&:step)
    assert_requested(:post, PROVIDER, times: 3) { |request| request.body.include?("Monday, November 23, 2026") }
    assert @head.study_guides.exists?(week_of: WEEK + 7)
  end

  test "the hourly run queues one job per due person on ai_batch, and asks the AI for nothing itself" do
    turn_on(users(:grandparent))
    stub_provider

    travel_to(MONDAY) do
      assert_enqueued_jobs 2, only: StudyGuide::PrepareJob do
        assert_enqueued_with(job: StudyGuide::PrepareJob, args: [ @head ], queue: "ai_batch") do
          assert_enqueued_with(job: StudyGuide::PrepareJob, args: [ users(:grandparent) ], queue: "ai_batch") { StudyGuide::PrepareJob.perform_now }
        end
      end
    end

    assert_not_requested :post, PROVIDER
    assert_equal "default", StudyGuide::PrepareJob.new.queue_name, "the run itself is never held up behind the preparations"
  end

  test "one person whose job the queue refuses is reported, and the next is still queued" do
    turn_on(users(:grandparent))
    first, second = [ @head, users(:grandparent) ].sort_by(&:id)
    enqueue = queue_adapter.method(:enqueue)
    refuse_first = ->(job) { job.arguments == [ first ] ? raise(SolidQueue::Job::EnqueueError, "full") : enqueue.call(job) }

    travel_to(MONDAY) do
      assert_enqueued_with(job: StudyGuide::PrepareJob, args: [ second ], queue: "ai_batch") do
        assert_error_reported(SolidQueue::Job::EnqueueError) { queue_adapter.stub(:enqueue, refuse_first) { StudyGuide::PrepareJob.perform_now } }
      end
    end
  end

  test "one person's job raising leaves the other people's jobs to prepare theirs" do
    grandparent = users(:grandparent)
    turn_on(grandparent)
    stub_request(:post, PROVIDER).to_return(status: 500).then.to_return { recorded_reply(it) }

    travel_to(MONDAY) do
      assert_raises(RubyLLM::ServerError) { prepare_due_people }
      perform_enqueued_jobs only: StudyGuide::PrepareJob
    end

    # The first person's first request fails, and the second person's three are answered.
    assert_requested :post, PROVIDER, times: 4
    assert_equal 1, StudyGuide.where(week_of: WEEK).count
    assert_empty StudyGuide::Preparation.all
  end

  test "skips a person who turns it off while the run is preparing someone else's" do
    grandparent = users(:grandparent)
    turn_on(grandparent)
    # During the first person's request, both turn it off: the second's job, queued by the same run, must not ask.
    stub_request(:post, PROVIDER).to_return do |request|
      [ @head, grandparent ].each(&:turn_off_study_guide)
      recorded_reply(request)
    end

    travel_to(MONDAY) { prepare_due_people }

    # The first person's run, already under way, asks for its three groups.
    assert_requested :post, PROVIDER, times: 3
    assert_equal 1, StudyGuide.where(week_of: WEEK).count
  end

  test "with a person, it prepares only theirs, at any hour" do
    turn_on(users(:grandparent))
    stub_provider

    # Turning the setting on enqueues it straight away.
    travel_to(MONDAY + 10.hours) { StudyGuide::PrepareJob.perform_now(@head) }

    assert_requested :post, PROVIDER, times: 3
    assert guide(@head)
    assert_nil guide(users(:grandparent))
  end

  test "with a person whose study guide is off, it does nothing" do
    @head.turn_off_study_guide
    stub_provider

    travel_to(MONDAY) { StudyGuide::PrepareJob.perform_now(@head) }

    assert_not_requested :post, PROVIDER
  end

  test "it runs every hour at minute 15 in production, so every zone has its 3am" do
    task = Rails.application.config_for(:recurring, env: "production").fetch(:prepare_study_guides)

    assert_equal "StudyGuide::PrepareJob", task[:class]
    assert_equal "every hour at minute 15", task[:schedule]
  end

  private
    # The hourly run, then each person's job it queued, as the ai_batch worker runs them. Jobs the setup queued (turning
    # the study guide on) are dropped first.
    def prepare_due_people
      clear_enqueued_jobs
      StudyGuide::PrepareJob.perform_now
      perform_enqueued_jobs only: StudyGuide::PrepareJob
    end

    def turn_on(user)
      user.accept_ai_terms(understood: "1")
      user.turn_on_study_guide
    end

    def guide(user)
      user.study_guides.find_by(week_of: WEEK)
    end

    def recorded_reply(request)
      { status: 200, body: study_guide_recording(request), headers: { "Content-Type" => "application/json" } }
    end

    def stub_provider
      stub_request(:post, PROVIDER).to_return { recorded_reply(it) }
    end
end
