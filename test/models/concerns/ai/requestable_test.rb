require "test_helper"

# What Ai::Requestable does for a host that keeps an Ai::Use (docs/design/ai.md, The request). Family study drafts
# count by status and give nothing back, so until meeting part drafts move onto it (#460), a host of its own over their
# table stands in.
class Ai::RequestableTest < ActiveSupport::TestCase
  class RefusedJob
    def self.perform_later(*) = false
  end

  class Host < ApplicationRecord
    self.table_name = "meeting_part_drafts"
    include Ai::Requestable

    has_one :use, class_name: "Ai::Use", foreign_key: :meeting_part_draft_id

    scope :in_progress, -> { where(status: "drafting") }

    private
      def request_job = RefusedJob
      def broadcast_finished = nil
  end

  test "a request the queue refused ends failed and gives back its use" do
    draft = meeting_part_draft

    Host.find(draft.id).request_later

    assert_equal "failed", draft.reload.status
    assert_not Ai::Use.exists?(meeting_part_draft_id: draft.id)
  end
end
