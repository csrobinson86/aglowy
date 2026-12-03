# One week's Get ready cards for one household (docs/design/meeting-prep.md, PrepWeek): a card for each of five parts of
# the week's two meetings, and the pages the AI used to write them. Filled in by Household#prepare_meeting_prep; its
# chat goes after 7 days, and the week stays 8 weeks.
class PrepWeek < ApplicationRecord
  include Fillable

  # By the week each is for, so a week stays 8 whole weeks after its own (PrepWeek::PurgeJob).
  KEEP_FOR = 8.weeks

  belongs_to :household
  # The database deletes cards and sources with their week (on_delete: :cascade).
  has_many :cards, -> { in_order_of(:step, PrepWeek::Card::STEPS.keys) }, inverse_of: :prep_week
  fills_in :cards

  scope :preloaded, -> { includes(:cards, :sources) }
  scope :expired, -> { where(week_of: ...Date.current.beginning_of_week(:monday) - KEEP_FOR) }

  # The cards a reply's fields hold for +steps+, as attributes for PrepWeek::Card: each step once, the first card for it
  # that passes PrepWeek::Card.attributes_from_reply (docs/design/meeting-prep.md, Checks before saving).
  def self.cards_from_reply(fields, steps:, copy_check:)
    Array(fields["cards"]).filter_map { PrepWeek::Card.attributes_from_reply(it, copy_check:) }
      .select { it[:step].in?(steps) }.uniq { it[:step] }
  end

  def cards_for(meeting)
    cards.select { it.meeting == meeting }
  end
end
