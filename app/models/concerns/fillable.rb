# A week the AI fills in a step at a time, never replacing a saved step, with the pages it used: Get ready's PrepWeek
# (docs/design/meeting-prep.md, The weekly AI job) and a person's StudyGuide (docs/design/study-guide.md, StudyGuide).
# Each names its step-keyed items with fills_in.
module Fillable
  extend ActiveSupport::Concern

  included do
    belongs_to :chat, optional: true
    has_many :sources, -> { order(:position) }, inverse_of: model_name.singular.to_sym
  end

  class_methods do
    # The items a run fills in, each with its own step: fills_in :cards.
    def fills_in(items)
      define_method(:filled_items) { public_send(items) }
      private :filled_items
    end
  end

  # Saves the items for steps that still have none, never touching a saved one (a parent's change to a card is kept),
  # with the pages not yet linked and the chat that asked. Self, or nil when no item is new: then nothing is saved, and
  # a new week isn't made.
  def fill_in(new_items, pages:, chat:)
    new_items = new_items.reject { it[:step].in?(filled_items.map(&:step)) }
    return if new_items.none?

    new_items.each { filled_items.build(it) }
    link(pages)
    update!(chat:)
    self
  end

  private
    # A page already linked isn't linked twice, and one whose search result has no title is left out, rather than
    # losing the items to the not-null title.
    def link(pages)
      linked = sources.map(&:url)
      pages.select { it[:title].present? && !it[:url].in?(linked) }
        .each.with_index(sources.size + 1) { |page, position| sources.build(position:, **page.slice(:url, :title)) }
    end
end
