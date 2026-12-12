# The Schedule a study form: friendly Date, Starts, Ends and Repeat values, saved as a
# FamilyStudy with starts_on, time_of_day and duration_minutes (docs/design/family-studies.md).
# Scheduled from a goal step, it links the step to the new study (docs/design/goals.md, "Schedule a step as a study").
class FamilyStudy::Scheduling
  include ActiveModel::Model
  include ActiveModel::Attributes

  attr_reader :household, :study

  attribute :topic, :string
  attribute :notes, :string
  attribute :starts_on, :date
  attribute :starts_at, :time
  attribute :ends_at, :time
  attribute :repeat, :string, default: "once"
  attribute :link_urls, default: -> { [] }
  attribute :link_url, :string
  attribute :files, default: -> { [] }
  attribute :goal_step_id, :string

  validates :starts_on, :starts_at, :ends_at, presence: true
  validates :repeat, inclusion: { in: ->(scheduling) { scheduling.repeat_choices.map(&:last) } }
  validate :starts_on_not_in_the_past, :ends_after_starts, :links_are_web_links, :files_are_allowed, :goal_step_is_free

  def initialize(household:, **attributes)
    @household = household
    # Today unless the form sent a date, even a blank one.
    super(starts_on: today, **attributes)
  end

  # Scheduling rule 5: what the date offers, as [label, value] for the Repeat select.
  def repeat_choices
    [ [ "Does not repeat", "once" ], [ "Daily", "daily" ] ].tap do |choices|
      next unless starts_on

      choices << [ "Weekly on #{weekday}", "weekly" ]
      choices << [ "Monthly on the #{FamilyStudy::ORDINALS[week_of_month - 1]} #{weekday}", "monthly" ]
      choices << [ "Monthly on the last #{weekday}", "monthly_last" ] if calendar.last_week_of_month?(starts_on)
    end
  end

  # Scheduling a goal step: its title as the topic, and its due date unless that's passed, when the date stays today.
  def fill_in_from(step)
    self.goal_step_id = step.id
    self.topic = step.title
    self.starts_on = step.due_on if step.due_on && step.due_on >= today
  end

  # Through the household's goals, so a crafted id from another household finds nothing.
  def goal_step
    household.goal_steps.find_by(id: goal_step_id) if goal_step_id.present?
  end

  # The links added to the list, then one still in the field, so nothing typed is lost.
  def links
    [ *link_urls, link_url ].compact_blank
  end

  # The files the drop zone uploaded, as signed blob ids. One that can't be found is dropped.
  def file_blobs
    @file_blobs ||= files.uniq.filter_map { ActiveStorage::Blob.find_signed(it) }
  end

  # Links the references typed by hand in the notes, as ScriptureLinkable does for a session's (Bible::Linker).
  # The linked notes are kept apart, so a form that shows again has exactly what was typed: Lexxy can't show an
  # attachment without the editor's own markup, and it gets linked again on the next save.
  def link_scriptures
    @linked_notes = (Bible::Linker.new(ActionText::Content.new(notes)).link.to_html if notes.present?)
  end

  # The study, its first session with the topic, notes, links and files, then the later sessions (scheduling rule 1).
  # Validated behind the lock on the household that Session#add_files takes, so the quota the files
  # were judged against still holds when they're attached. Every goal step write takes that lock too,
  # so the step is still free when it's linked, in the same transaction.
  def save
    household.transaction do
      household.lock!
      next false unless valid?

      @study = household.schedule_family_study(topic: topic.presence, notes: (@linked_notes || notes).presence, links: links, files: file_blobs, **study_attributes)
      goal_step&.update!(family_study: study) if study.persisted?
      study.persisted?
    end
  end

  private
    def study_attributes
      { starts_on: starts_on, time_of_day: starts_at.strftime("%H:%M"), duration_minutes: duration_minutes, **repetition }
    end

    def repetition
      case repeat
      when "monthly"      then { frequency: "monthly", week_of_month: week_of_month }
      when "monthly_last" then { frequency: "monthly", week_of_month: -1 }
      else { frequency: repeat }
      end
    end

    def duration_minutes
      ((ends_at - starts_at) / 60).floor
    end

    def weekday
      I18n.l(starts_on, format: :weekday)
    end

    def week_of_month
      calendar.week_of_month_for(starts_on)
    end

    # The week-of-month rules live on FamilyStudy, so the form and the schedule can't disagree.
    def calendar
      @calendar ||= FamilyStudy.new
    end

    def today
      Time.current.in_time_zone(household.time_zone).to_date
    end

    # Read behind the household's lock, so another adult can't have linked it, ticked it done, or finished its goal, in the meantime.
    def goal_step_is_free
      return if goal_step_id.blank?

      step = goal_step
      if step.nil?
        errors.add(:base, "That goal step isn't in this household")
      elsif step.family_study_id?
        errors.add(:base, "That step is already scheduled as a family study")
      elsif step.done?
        errors.add(:base, "That step is already done")
      elsif !step.goal.open?
        errors.add(:base, "That step's goal is finished")
      end
    end

    def starts_on_not_in_the_past
      errors.add(:starts_on, "can't be in the past") if starts_on && starts_on < today
    end

    # Shown on the "Add a link" field. A refused link from the list goes back into the field,
    # since the list has no way to edit or remove one; a valid link in the field moves to the list.
    def links_are_web_links
      refused = links.reject { FamilyStudy::Resource.new(url: it).web_link? }
      return if refused.empty?

      errors.add(:link_url, FamilyStudy::Resource::NOT_A_WEB_LINK)
      self.link_urls = links - refused
      self.link_url = refused.join(" ")
    end

    # Judged on the bytes, as the resource will judge them once attached. A refused file leaves the
    # list, so the form keeps only the good ones; the error goes by the drop zone.
    def files_are_allowed
      @file_blobs = file_blobs.select do |blob|
        blob.identify_without_saving
        problem = FamilyStudy::Resource::FileCheck.new(content_type: blob.content_type, byte_size: blob.byte_size).problem
        errors.add(:files, "#{blob.filename} #{problem}") if problem
        problem.nil?
      end
      errors.add(:files, household.storage_full_message) if file_blobs.any? && !household.fits_in_storage?(household.storage_added_by(file_blobs))
    end

    # Both times are on the same day, so an end after midnight looks like one before the start.
    # Judged in whole minutes, the unit the study stores.
    def ends_after_starts
      if starts_at && ends_at && duration_minutes < 1
        errors.add(:ends_at, "must be after Starts. Studies that end after midnight aren't supported.")
      end
    end
end
