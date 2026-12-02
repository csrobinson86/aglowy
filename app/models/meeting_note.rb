# One person's notes from one meeting in one week, part by part on the meeting's outline.
# Personal content: it belongs to its author, never to a household (docs/design/meeting-notes.md).
class MeetingNote < ApplicationRecord
  include Helpable, Shareable, Taggable

  PROGRAM_URL = "https://wol.jw.org/en/wol/meetings/r1/lp-e"
  TITLES = { "midweek" => "Life and Ministry", "weekend" => "Weekend meeting" }.freeze

  belongs_to :user
  has_many :parts, -> { order(:position) }, dependent: :destroy
  has_many :gems, -> { order(:position) }, dependent: :delete_all
  # Deleting the note takes its "shared with you" notifications with it (docs/design/notifications.md, Models).
  has_many :notifications, as: :subject, dependent: :delete_all

  # Only Living as Christians parts can be removed (only_repeating_parts_removed); new ones come from revise!.
  accepts_nested_attributes_for :parts, allow_destroy: true
  accepts_nested_attributes_for :gems, allow_destroy: true

  enum :kind, %w[ midweek weekend ].index_by(&:itself), validate: true

  # Also applies to lookups, so start_meeting_note finds the note from any day of its week.
  normalizes :week_of, with: -> { it.to_date.beginning_of_week(:monday) }

  validates :week_of, presence: true
  validate :only_repeating_parts_removed

  scope :preloaded, -> { includes(:user, :gems, :shared_households, :marks, :finds, :answer, drawings: { image_attachment: :blob }, parts: :rich_text_notes) }
  scope :newest_first, -> { order(week_of: :desc, kind: :desc) }
  # Grouped a week at a time, newest week first, with Life and Ministry before the weekend in each week
  # (docs/design/notes.md, Earlier, a week at a time).
  scope :in_week_order, -> { reorder(week_of: :desc, kind: :asc, created_at: :asc) }
  # The distinct weeks with notes, newest first, so a Page counts weeks, not notes.
  scope :weeks, -> { unscope(:includes).select(:week_of).distinct.reorder(week_of: :desc) }

  def outline
    Outline.new(kind: kind, version: outline_version)
  end

  # Builds every part the outline starts with, in order; a repeating part starts with one.
  def build_parts
    outline.parts.each.with_index(1) { |part, position| parts.build(key: part.key, position: position) }
  end

  # Saves the edit form: titles and notes, with Living as Christians parts and gems added and removed.
  # A part added in the form is always a Living as Christians part, numbered after the others; a new
  # gem is numbered after the other gems. Keys and positions never come from the form. A block is given the note
  # once the form's values are in, before saving.
  def revise!(attributes)
    assign_attributes(attributes)
    yield self if block_given?
    number_new(parts) { |part, position| part.assign_attributes(key: "living_part", position: position) }
    number_new(gems) { |gem, position| gem.position = position }
    save!
  end

  # The parts the person has written something in. Gems are counted on their own.
  def filled_parts
    parts.select(&:filled?)
  end

  # Each outline section with its filled parts in the outline's order, leaving out sections with none.
  # A part added later has the highest position, but still comes before the Congregation Bible Study.
  # Spiritual Gems counts as filled when the note has gems.
  def filled_sections
    shown = parts.select { it.filled? || (it.key == "spiritual_gems" && gems.any?) }
    outline.sections.filter_map do |section|
      keys = section.parts.map(&:key)
      filled = shown.select { keys.include?(it.key) }.sort_by { [ keys.index(it.key), it.position ] }
      [ section, filled ] if filled.any?
    end
  end

  # The author's own meeting parts in a midweek note's week, soonest first, for the lines under its header. The page shows
  # them only to the author, never on a note someone else shared (docs/design/meeting-parts.md, On the calendar and the
  # meeting note).
  def meeting_parts
    midweek? ? user.meeting_parts.where(meeting_on: week_of...week_of + 7).order(:meeting_on, :created_at) : MeetingPart.none
  end

  # The week's program on wol.jw.org, by ISO week: week 27 of 2026 is 29 June–5 July. A meeting part links to it too.
  def self.program_url(week_of)
    "#{PROGRAM_URL}/#{week_of.cwyear}/#{week_of.cweek}"
  end

  def program_url
    self.class.program_url(week_of)
  end

  # "Week of November 16–22, 2026", or "Weekend of November 21–22, 2026".
  def display_week
    weekend? ? "Weekend of #{date_range(week_of + 5, week_of + 6)}" : "Week of #{date_range(week_of, week_of + 6)}"
  end

  private
    def number_new(records, &assign)
      last = records.reject(&:new_record?).map(&:position).max.to_i
      records.select(&:new_record?).each.with_index(last + 1, &assign)
    end

    def only_repeating_parts_removed
      parts.select(&:marked_for_destruction?).reject(&:repeats?).each { errors.add(:parts, "can't lose #{it.label}") }
    end

    def date_range(first, last)
      if first.year != last.year
        "#{first.strftime("%B %-d, %Y")}–#{last.strftime("%B %-d, %Y")}"
      elsif first.month != last.month
        "#{first.strftime("%B %-d")}–#{last.strftime("%B %-d, %Y")}"
      else
        "#{first.strftime("%B %-d")}–#{last.strftime("%-d, %Y")}"
      end
    end
end
