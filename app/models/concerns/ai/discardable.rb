# A draft the person can stop while it's being written, or discard once it's done: MeetingPart::Draft and
# FamilyStudy::Draft, with their statuses. Each write is conditional, so a Stop and a job's final write never overwrite
# each other (docs/design/ai.md, Traps).
module Ai::Discardable
  extend ActiveSupport::Concern

  # Keeps its use: a stopped request counts, as the AI may already have been called.
  def stop
    change_status_to "stopped", from: self.class.drafting
  end

  # Only a draft that's done and still counts, so discarding never makes a failed or flagged one count.
  def discard
    change_status_to "discarded", from: self.class.where.not(status: [ "drafting", *Ai::Requestable::UNCOUNTED_STATUSES ])
  end

  # Stops a draft still being written, or discards one that's done, including one whose job finished after it was read.
  def stop_or_discard
    stop || discard
  end

  private
    def change_status_to(status, from:)
      (from.where(id: id).update_all(status: status, updated_at: Time.current) == 1).tap { reload }
    end
end
