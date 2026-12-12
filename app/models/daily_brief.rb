# One day's brief for a person, made from a copy of their plan (docs/design/daily-brief.md, DailyBrief). It reads its
# own copy, never the live plan, so editing the plan can't change or break a brief already made (Trap 7). The one
# exception is a focus area's linked goal, which Aglowy shows from the live plan and isn't in the copy (linked_goals).
# One a day per person, by a unique index.
class DailyBrief < ApplicationRecord
  # Today's thought, shared with a household with no notification: it declares none (For the children, and sharing).
  include Shareable

  # A brief takes six requests at most, whatever their endings, as a failed one gives its use back (Trap 14).
  MAX_WRITINGS = 6
  # The evening questions open at 6:00 PM in the person's zone (This evening).
  EVENING_OPENS_AT = 18
  # The brief's sections in the page's order (The brief). The page, its flow, From this morning and Keep in Notes walk it.
  SECTION_ORDER = %i[ daily_text reading quality appreciation focus faith ].freeze

  belongs_to :user
  # Oldest first. Deleting a brief deletes its writings' chats, and the database the writings with them.
  has_many :writings, -> { order(:created_at, :id) }, class_name: "DailyBrief::Writing", inverse_of: :daily_brief, dependent: :destroy

  # The sections, the focus areas and that weekday's row, as they were when the brief was made.
  encrypts :plan

  # Kept as long as their writings' chats, only so the next briefs can avoid repeating them (The purpose).
  scope :expired, -> { where(on: ...Ai::Purpose.find(Writing::PURPOSE).keep_for.ago.to_date) }
  # The briefs on +date+ the morning job is done with, as Plan#prepared? says in Ruby: keep the two in step. A writing of
  # any status, or a person without the current AI terms (The morning job).
  scope :prepared_on, ->(date) do
    accepted = Ai::Acceptance.where(version: Rails.configuration.x.ai.terms_version).select(:user_id)
    where(on: date).and(where(id: Writing.select(:daily_brief_id)).or(where.not(user_id: accepted)))
  end
  # Today's briefs, by the household's date, that the others there shared with it, oldest first, with what Home's card
  # reads (For the children, and sharing).
  scope :thoughts_shared_with, ->(household, viewer) do
    shared_by_others_with(household, viewer).where(on: household.today).includes(:user, :writings).order(:created_at)
  end

  # The AI part, written, with its own chat and its use, then written in the background; or an unsaved writing with an
  # error saying why not: :not_allowed unless it's the person's own brief and they may have AI drafts, :paused while
  # their plan is paused, :written with first: true once the brief has a writing of any status, :busy while one is being
  # written, and :limit at the day's 3 or the brief's 6. Every check runs under the person's lock, the one Plan#pause
  # takes, so two at once make one and can't both take the last one. The job is queued once the lock is let go: it's in
  # another database, and a worker could otherwise start before the writing is committed (How a writing runs). The
  # morning job's writing waits on ai_batch with the weekly preparations; one the person asks for doesn't.
  def write(by:, first: false, morning: false)
    writing = by.with_lock do
      reason, message = write_refusal(by, first:)
      next Writing.new(daily_brief: self).tap { it.errors.add(:base, reason, message:) } if reason

      writings.create!(chat: Chat.new(user: by, purpose: Writing::PURPOSE), use: Ai::Use.new(user: by, purpose: Writing::PURPOSE))
    end

    writing.tap { it.request_later(queue: (:ai_batch if morning)) if it.persisted? }
  end

  # The newest written writing: what the page shows. "Another angle" adds one, and the earlier stays until the purge.
  def writing
    writings.reverse.find(&:written?)
  end

  # The newest writing of any status: one being written, or one that ended without a brief (The brief, its states). It
  # reads the writings #writing loads, so the two cost one query.
  def latest_writing
    writings.to_a.last
  end

  # Whether it's the brief for +today+, the date the page reads once, so it and Today in Aglowy agree across midnight.
  def today?(today)
    on == today
  end

  # The newest written writing's box for the children, when children is on in the brief's copy of the plan; nil when it's
  # off, with no written writing, or when the checks left both of its fields empty (For the children, and sharing).
  def children_section
    writing&.section(:children)&.compact_blank.presence if section?(:children)
  end

  # How many more writings it can have today: the person's left of their 3, or the brief's left of its 6, whichever is
  # fewer. Zero is "No more today".
  def writings_left
    [ user.ai_uses_left_today(Writing::PURPOSE), MAX_WRITINGS - writings.count ].min.clamp(0..)
  end

  # The person's plan is paused, read afresh: brief.write and the writing's job ask under the person's lock.
  def paused?
    DailyBrief::Pause.joins(:plan).exists?(daily_brief_plans: { user_id: })
  end

  def sections
    plan.fetch("sections")
  end

  def section?(name)
    name.to_s.in?(sections)
  end

  # The copy's focus areas and day, as unsaved records, so they read as the plan's do: a topic by its focus area, its
  # scriptures as references.
  def focus_areas
    @focus_areas ||= plan.fetch("focus_areas").map { copied(DailyBrief::FocusArea, it) }
  end

  def day
    @day ||= copied(DailyBrief::Day, plan.fetch("day"))
  end

  def topic_for(focus_area)
    day.topic_for(focus_area)
  end

  def quality_area
    focus_areas.find(&:quality?)
  end

  def appreciation_area
    focus_areas.find(&:appreciation?)
  end

  # "Your focus today": one row each, in the plan's order.
  def role_areas
    focus_areas.select(&:role?)
  end

  # The sections on in the brief's copy of the plan, in SECTION_ORDER.
  def shown_sections
    SECTION_ORDER.select { shown_section?(it) }
  end

  # The goals linked to its focus areas, by focus area id, read from the live plan when the page renders rather than
  # from the copy (the story, #310): a goal's next step changes through the day, and one completed, archived or deleted
  # since isn't shown. Nothing about a goal is in the copy, so none of it is ever sent to the AI (Trap 2).
  def linked_goals
    @linked_goals ||= DailyBrief::FocusArea.joins(:plan).where(id: focus_areas.map(&:id), daily_brief_plans: { user_id: })
      .includes(goal: [ :completion, :archival, { steps: %i[ assignments completions ] } ])
      .filter_map { |area| [ area.id, area.linked_goal ] if area.linked_goal }.to_h
  end

  # Where the day's reading starts: the chapter it names, "Matthew 5" for "Matthew 5 to John" or "Matthew 5:3–12", or the
  # first chapter of its first book, "Matthew 1" for "Matthew – John". Nil when the box is empty or doesn't start with a book.
  def reading_start
    first = day.reading.to_s.split(/[–—,-]| to /i).first.to_s.sub(/:.*\z/, "")
    Bible::Reference.parse(first) || Bible::Reference.parse("#{first} 1")
  end

  # The newest written writing's questions to end the day, when evening is on in the brief's copy of the plan: 3 or 4
  # (The reply), each with its text and the section it looks back on. None without a written writing.
  def evening_questions
    section?(:evening) ? Array(writing&.section(:evening)) : []
  end

  # From 6:00 PM on the brief's own day, in the person's zone; an earlier day's evening has opened already.
  def evening_open?(now)
    now >= on.in_time_zone(user.calendar_time_zone).change(hour: EVENING_OPENS_AT)
  end

  # The day's text on wol.jw.org, in English. Aglowy links to it and never fetches it.
  def daily_text_url
    "https://wol.jw.org/en/wol/dt/r1/lp-e/#{on.year}/#{on.month}/#{on.day}"
  end

  # The first time the person saw it, on its page: the one fact the pause rule reads (Trap 5). Set once, under the brief's
  # lock, so two pages opened at once keep the first time.
  def mark_seen
    return if seen_at

    with_lock { update!(seen_at: Time.current) unless seen_at }
  end

  # A copy kept as one of the owner's own notes, titled with its date (Keep in Notes, and print). The body is our own
  # partial, every field escaped and every reference a scripture link (Trap 11), from the newest written writing or,
  # with none, the parts from the plan. Nothing links it back, so it stays when the brief is purged; keeping it twice
  # makes two.
  def keep_as_note
    user.personal_notes.new(title: "Daily brief · #{I18n.l(on, format: :weekday_month_day)}", body: note_html).tap do |note|
      note.link_scriptures
      note.save!
    end
  end

  private
    def notifies_when_shared? = false

    def note_html
      ApplicationController.render(partial: "daily_briefs/note", locals: { brief: self, writing: })
    end

    def write_refusal(by, first:)
      if by != user || !(by.may_have_daily_brief? && by.accepted_ai_terms?)
        [ :not_allowed, "Only you, as a head or adult with AI drafts turned on, can have your brief written" ]
      elsif paused?
        [ :paused, "Your daily brief is paused" ]
      elsif first && writings.exists?
        [ :written, "This brief has been written already" ]
      elsif writings.writing.exists?
        [ :busy, "This brief is being written" ]
      elsif writings_left.zero?
        [ :limit, "No more today" ]
      end
    end

    # The one place each section's rule is written: three by the plan's sections, the quality and appreciation by their
    # focus area, and Your focus by its role focus areas.
    def shown_section?(name)
      case name
      when :daily_text, :reading then section?(name)
      when :quality then quality_area.present?
      when :appreciation then appreciation_area.present?
      when :focus then role_areas.any?
      when :faith then section?(:faith_example)
      end
    end

    # Only the columns the record still has, so a brief kept from before a column changed still reads.
    def copied(model, attributes)
      model.new(attributes.slice(*model.attribute_names)).tap(&:readonly!)
    end
end
