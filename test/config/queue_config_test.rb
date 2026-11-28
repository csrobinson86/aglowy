require "test_helper"

# Production's Solid Queue workers (config/queue.yml). Each names its queues, so the hour-long AI preparations on
# ai_batch have their own and never hold up drafts, answers or emails (CLAUDE.md, Background Jobs). A job on a queue no
# worker takes would never run, and nothing would say so.
class QueueConfigTest < ActiveSupport::TestCase
  WORKERS = Rails.application.config_for(:queue, env: "production").fetch(:workers)
  TAKEN = WORKERS.flat_map { Array(it[:queues]) }

  test "exactly one worker takes ai_batch, and none takes every queue" do
    assert_equal 1, WORKERS.count { Array(it[:queues]).include?("ai_batch") }
    assert_equal [ "ai_batch" ], WORKERS.find { Array(it[:queues]).include?("ai_batch") }[:queues]
    assert_not_includes TAKEN, "*"
  end

  test "every job's queue is one a worker takes" do
    # A mail's job picks its queue from the mailer's setting.
    jobs = ActiveJob::Base.descendants - [ ActionMailer::MailDeliveryJob ]

    jobs.each { assert_includes TAKEN, it.new.queue_name, "#{it.name} is on a queue no worker takes" }
    assert_includes TAKEN, ActionMailer::Base.deliver_later_queue_name || "default"
  end

  test "the AI preparations for one household or person are on ai_batch" do
    [ ListeningGame::PrepareJob.new(households(:home)), PrepWeek::PrepareJob.new(households(:home)), StudyGuide::PrepareJob.new(users(:head)) ].each do
      assert_equal "ai_batch", it.queue_name, it.class.name
    end
  end
end
