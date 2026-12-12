require "test_helper"

class DailyBriefsHelperTest < ActionView::TestCase
  test "evening_title follows the count" do
    assert_equal "Four questions to end the day", evening_title(4)
    assert_equal "Three questions to end the day", evening_title(3)
    assert_equal "One question to end the day", evening_title(1)
  end

  test "evening_from names the section by its name in the brief, or keeps the AI's own word" do
    users(:head).update!(time_zone: "Central Time (US & Canada)")
    travel_to(Time.utc(2026, 11, 14, 12)) { DailyBrief::Plan.start(users(:head), starter: "husband_and_father") }
    brief = users(:head).daily_brief_plan.prepare_brief(on: Date.new(2026, 11, 17))
    writing = DailyBrief::Writing.new(result: { "quality" => { "name" => "Patience" } })

    assert_equal "Daily text", evening_from(brief, writing, "daily_text")
    assert_equal "Bible reading", evening_from(brief, writing, "reading")
    assert_equal "Patience", evening_from(brief, writing, "quality")
    assert_equal brief.appreciation_area.name, evening_from(brief, writing, "appreciation")
    assert_equal "Your focus", evening_from(brief, writing, "focus")
    assert_equal "Imitate their faith", evening_from(brief, writing, "faith")
    assert_equal "Looking back honestly", evening_from(brief, writing, "Looking back honestly")
    assert_nil evening_from(brief, writing, "")
  end

  # The day's flow under the thread and This evening's From this morning walk the brief's sections in order.
  test "brief_flow links each section the writing wrote, in order, and leaves out one that's off" do
    plan = started_plan
    flow = ->(brief) { brief_flow(brief, saved_writing(brief)).map(&:last) }

    assert_equal %w[ daily-brief-daily-text daily-brief-reading daily-brief-quality daily-brief-appreciation daily-brief-focus daily-brief-faith ],
                 flow.(plan.prepare_brief(on: Date.new(2026, 11, 17)))

    plan.update!(sections: DailyBrief::Plan::SECTIONS - [ "reading" ])
    assert_equal %w[ daily-brief-daily-text daily-brief-quality daily-brief-appreciation daily-brief-focus daily-brief-faith ],
                 flow.(plan.prepare_brief(on: Date.new(2026, 11, 18)))
  end

  test "morning_rows has a row for each section, in order, and leaves out one that's off" do
    plan = started_plan
    labels = ->(brief) { morning_rows(brief, saved_writing(brief)).map(&:label) }
    appreciation = plan.focus_areas.appreciation.sole.name

    assert_equal [ "Daily text", "Bible reading", "Quality", appreciation, "Your focus", "Imitate their faith" ],
                 labels.(plan.prepare_brief(on: Date.new(2026, 11, 17)))

    plan.focus_areas.quality.delete_all
    assert_equal [ "Daily text", "Bible reading", appreciation, "Your focus", "Imitate their faith" ],
                 labels.(plan.prepare_brief(on: Date.new(2026, 11, 18)))
  end

  private
    def started_plan
      users(:head).update!(time_zone: "Central Time (US & Canada)")
      travel_to(Time.utc(2026, 11, 14, 12)) { DailyBrief::Plan.start(users(:head), starter: "husband_and_father") }
    end

    # The saved reply's fields (test/fixtures/files/ai/daily_brief.json), as the checks keep them.
    def saved_writing(brief)
      body = JSON.parse(file_fixture("ai/daily_brief.json").read)
      daily_brief_writing(brief, status: "written", result: JSON.parse(body["content"].filter_map { it["text"] }.join))
    end
end
