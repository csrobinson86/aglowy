# Asking the AI in the background, the same steps for every feature (docs/design/ai.md, The request): the job, then
# moderation, then the AI under the feature's purpose, then the feature's checks before anyone sees a word of the reply,
# then its ending, which never overrides a Stop. Only progress lines stream while it runs. The host defines the hooks:
# scope :in_progress, request_job, chat, typed_text, sent_text, finish_checked, broadcast_finished and progress.
module Ai::Requestable
  extend ActiveSupport::Concern

  # The endings that give back the request's use (docs/design/ai.md, safety measure 9).
  UNCOUNTED_STATUSES = %w[ flagged failed ].freeze
  # A Stop is looked for at the first chunk, then at most this often.
  STOP_CHECK_EVERY = 1.second

  # A job the queue refused would leave the request in progress with nothing to ask it, using one of the day's.
  # Active Job returns false for its own EnqueueError; Solid Queue raises its own, which Active Job doesn't rescue.
  # Anything else ends it failed too, and is raised. +queue+, when the feature's job goes on a queue other than its own.
  def request_later(queue: nil)
    finish "failed" unless (queue ? request_job.set(queue:) : request_job).perform_later(id)
  rescue SolidQueue::Job::EnqueueError => error
    Rails.error.report(error)
    finish "failed"
  rescue
    finish "failed"
    raise
  end

  # One stopped while its job waited, or while moderation ran, never reaches the AI. A provider's failure is reported,
  # with the purpose and the record and never what was asked.
  def request_now
    return unless may_send?
    return finish("flagged") if Ai::Moderation.flagged?(typed_text)
    return unless may_send?

    reply = catch(:stopped) { chat.ask_within_purpose(sent_text, stream: ->(chunk) { streamed(chunk) }) }
    return unless reply

    progress :checking, pages: reply.search_results.size
    reply.off_topic? ? finish("off_topic") : finish_checked(reply)
  rescue *Ai::PROVIDER_ERRORS => error
    Rails.error.report(error, context: { purpose: purpose.name, record: to_gid.to_s })
    finish "failed"
  rescue
    finish "failed"
    raise
  end

  private
    def purpose
      @purpose ||= Ai::Purpose.find(chat.purpose)
    end

    def may_send?
      still_in_progress?
    end

    # Past the query cache, which a job has on: a Stop comes from another process, and nothing this request writes while
    # it waits would clear the cache, so the same query would keep its first answer.
    def still_in_progress?
      self.class.uncached { self.class.in_progress.exists?(id) }
    end

    def give_back_use
      use&.delete
    end

    # Never the chunk's text, which is unchecked. A Stop ends the request here, noticed at the first chunk STOP_CHECK_EVERY after the last look.
    def streamed(chunk)
      throw :stopped if stop_check_due? && !still_in_progress?
      return if @writing_shown || chunk.content.blank?

      @writing_shown = true
      progress :writing
    end

    # Time.current, so a test can travel past it.
    def stop_check_due?
      return false if @stop_checked_at&.after?(STOP_CHECK_EVERY.ago)

      @stop_checked_at = Time.current
    end

    # Only while still in progress, so a Stop holds (docs/design/ai.md, Traps); a failed or flagged ending gives back
    # its use in the same transaction; and only an ending this wrote, still standing when re-read, is broadcast.
    def finish(status, **columns)
      written = transaction do
        (self.class.in_progress.where(id:).update_all(status:, **columns, updated_at: Time.current) == 1).tap do
          give_back_use if it && status.in?(UNCOUNTED_STATUSES)
        end
      end

      broadcast_finished if written && reload.status == status
    end

    def kept_sources(reply)
      Ai::SourceLink.keep(reply.sources, search_results: reply.search_results, allowed_hosts: purpose.allowed_hosts)
    end

    def copy_checked(fields, reply)
      Ai::CopyCheck.clean(fields, citations: reply.sources, overlap_words: purpose.copy_overlap_words, quote_max_words: purpose.quote_max_words).first
    end
end
