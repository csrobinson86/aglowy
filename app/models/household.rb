class Household < ApplicationRecord
  include ListeningGamePreparable, MeetingPrepPreparable

  # The roles a head can give someone they add; headship is never handed out here.
  MEMBER_ROLES = %w[ adult child ].freeze

  # Never dependent: :destroy on users: a shared-custody child belongs to other households too.
  has_many :memberships, dependent: :destroy
  has_many :active_memberships, -> { active.by_role }, class_name: "Membership", inverse_of: :household
  has_many :users, through: :memberships
  has_many :family_studies, dependent: :destroy
  has_many :family_study_sessions, through: :family_studies, source: :sessions, class_name: "FamilyStudy::Session"
  has_many :family_study_resources, through: :family_study_sessions, source: :resources, class_name: "FamilyStudy::Resource"
  has_many :goals, dependent: :destroy
  has_many :invitations, dependent: :delete_all
  has_many :goal_steps, through: :goals, source: :steps, class_name: "Goal::Step"
  has_one :meeting_helper, dependent: :delete
  has_one :meeting_prep, dependent: :delete
  has_many :chats, dependent: :destroy
  has_many :events, class_name: "Household::Event", dependent: :delete_all
  # Bags in the order they were made; the database takes their items with them (on_delete: :cascade).
  has_many :go_bags, -> { order(:id) }, dependent: :delete_all
  has_many :go_bag_items, through: :go_bags, source: :items, class_name: "GoBag::Item"
  has_many :go_bag_categories, -> { order(:position) }, class_name: "GoBag::Category", dependent: :delete_all
  # The weekly previews about it (docs/design/notifications.md, Models).
  has_many :notifications, as: :subject, dependent: :delete_all
  # Their chats take them first (on_delete: :cascade).
  has_many :family_study_drafts, class_name: "FamilyStudy::Draft", dependent: :delete_all do
    # The drafts that use one of today's, since midnight where the household lives (docs/design/ai.md, Traps).
    def counted_today
      counted.where(created_at: proxy_association.owner.today.in_time_zone(proxy_association.owner.time_zone)..)
    end

    def left_today
      [ FamilyStudy::Draft.daily_limit - counted_today.count, 0 ].max
    end
  end

  MEETING_KINDS = %w[ midweek weekend ].freeze
  MEETING_TIME_ATTRIBUTES = %i[ midweek_meeting_wday midweek_meeting_time weekend_meeting_wday weekend_meeting_time ].freeze

  # Meeting times are wall-clock times in the household's own zone, never converted through the app's.
  self.skip_time_zone_conversion_for_attributes = %i[ midweek_meeting_time weekend_meeting_time ]

  # The households where it's now that hour, on that weekday (0 is Sunday) if one is given, each in its own zone: the
  # hourly notification jobs ask for theirs (docs/design/notifications.md, Recurring jobs; Trap 2).
  scope :at_local_hour, ->(hour, wday: nil, now: Time.current) do
    zones = ActiveSupport::TimeZone.all.map { now.in_time_zone(it) }.select { it.hour == hour && (wday.nil? || it.wday == wday) }
    where(time_zone: zones.map { it.time_zone.name })
  end

  validates :name, presence: true
  validates :time_zone, inclusion: { in: ActiveSupport::TimeZone.all.map(&:name) }
  validates :midweek_meeting_wday, :weekend_meeting_wday, inclusion: { in: 0..6 }, allow_nil: true
  # The database holds them all-or-none; the form asks for all four (docs/design/meeting-helper.md, Pages).
  validates(*MEETING_TIME_ATTRIBUTES, presence: true, on: :meeting_times)

  def self.create_with_head(household:, head:)
    transaction do
      create!(household).tap { it.memberships.create!(user: head, role: :head) }
    end
  end

  def add_member(name:, role:)
    raise ArgumentError, "add_member adds adults or children, not heads" unless role.to_s.in?(MEMBER_ROLES)

    transaction do
      memberships.create!(user: User.create!(name: name), role: role)
    end
  end

  # The people whose times show on this calendar: an active seat here that shares. Someone who leaves stops appearing,
  # and their row stays harmless (docs/design/calendar.md, Membership::TimeSharing).
  def members_sharing_times
    users.merge(memberships.active.sharing_times)
  end

  # Today where the household lives. Date.current is the app's zone, which can be a day ahead or behind.
  def today
    Time.current.in_time_zone(time_zone).to_date
  end

  # The household's files share one quota; links don't count (docs/design/family-studies.md, Files).
  # One SUM over the blobs attached to its file resources, never loading them.
  def storage_used
    stored_blobs.sum(:byte_size)
  end

  # What attaching the blobs would add: one the household already stores counts once, as storage_used counts it.
  def storage_added_by(blobs)
    stored_ids = stored_blobs.where(id: blobs.filter_map(&:id)).pluck(:id)
    blobs.uniq.reject { it.id.in?(stored_ids) }.sum(&:byte_size)
  end

  def storage_quota
    Rails.configuration.x.storage.household_quota
  end

  def storage_nearly_full?
    storage_used >= storage_quota * Rails.configuration.x.storage.warning_ratio
  end

  def storage_full?
    storage_used >= storage_quota
  end

  def fits_in_storage?(byte_size)
    storage_used + byte_size <= storage_quota
  end

  # Rounded down, so the warning never says 100% while there's still room.
  def storage_percent_used
    storage_used * 100 / storage_quota
  end

  def storage_quota_in_words
    ActiveSupport::NumberHelper.number_to_human_size(storage_quota)
  end

  def storage_full_message
    "Your household has used its #{storage_quota_in_words} of file storage. Remove some files to add more."
  end

  # The settings page's name and time zone, saved together behind the household's lock. A new zone keeps every
  # study ahead at the same local time (docs/design/invitations.md, Household settings; gotcha 14).
  def update_settings(attributes)
    transaction do
      lock!
      assign_attributes(attributes)
      next false unless valid?

      keep_sessions_at_local_time(from: time_zone_was) if time_zone_changed?
      save!
    end
  rescue ActiveRecord::RecordNotUnique
    # Only zones a day apart can do this: a daily study's session lands on the slot of one that's over and keeps it.
    errors.add(:time_zone, "can't be used: it's a day from the current zone, so a daily study would have two sessions in one slot")
    false
  end

  def change_time_zone(zone)
    update_settings(time_zone: zone)
  end

  def change_meeting_times(midweek_wday:, midweek_time:, weekend_wday:, weekend_time:)
    assign_attributes(midweek_meeting_wday: midweek_wday, midweek_meeting_time: midweek_time,
                      weekend_meeting_wday: weekend_wday, weekend_meeting_time: weekend_time)
    save(context: :meeting_times)
  end

  def meeting_times_set?
    MEETING_TIME_ATTRIBUTES.all? { self[it].present? }
  end

  # Each kind's occurrence in the previous, this and next week where the household lives: the previous week catches a
  # late Sunday meeting still running after midnight (docs/design/meeting-helper.md, Meeting times).
  def current_or_next_meeting(now = Time.current)
    return unless meeting_times_set?

    monday = now.in_time_zone(time_zone).to_date.beginning_of_week(:monday)
    [ monday.prev_week, monday, monday.next_week ].product(MEETING_KINDS)
      .map { |week, kind| meeting_in(week, kind) }
      .select { it.current_until > now }
      .min_by(&:starts_at)
  end

  # Every meeting on the dates in the range, a week at a time from its Monday, built like current_or_next_meeting
  # (docs/design/calendar.md, How a calendar is put together).
  def meetings_between(range)
    return [] unless meeting_times_set?

    range.first.beginning_of_week(:monday).step(range.last, 7).to_a.product(MEETING_KINDS)
      .map { |week, kind| meeting_in(week, kind) }
      .select { range.cover?(it.starts_at.to_date) }
      .sort_by(&:starts_at)
  end

  # The day of the next midweek meeting, today or after where the household lives, or nil before meeting times are set.
  # A new meeting part's date starts here (docs/design/meeting-parts.md, Add or edit a part).
  def next_midweek_meeting_on
    return unless meeting_times_set?

    today.then { it + (midweek_meeting_wday - it.wday) % 7 }
  end

  # The midweek meeting in this week, Monday to Sunday where the household lives, whichever kind comes first and whether
  # or not it's over, or nil before meeting times are set. It's the week a listening game is for
  # (docs/design/listening-game.md).
  def this_weeks_midweek_meeting(now = Time.current)
    meeting_in(now.in_time_zone(time_zone).to_date.beginning_of_week(:monday), "midweek") if meeting_times_set?
  end

  # This week's two meetings, Monday to Sunday where the household lives, the next first and those that have passed
  # after it, or none before meeting times are set (docs/design/meeting-prep.md, On her tablet).
  def this_weeks_meetings(now = Time.current)
    return [] unless meeting_times_set?

    monday = now.in_time_zone(time_zone).to_date.beginning_of_week(:monday)
    MEETING_KINDS.map { meeting_in(monday, it) }.sort_by { [ it.passed?(now) ? 1 : 0, it.starts_at ] }
  end

  # True for the whole of the meeting's day, including after it ends.
  def meeting_day?(now = Time.current)
    current_or_next_meeting(now)&.starts_at&.to_date == now.in_time_zone(time_zone).to_date
  end

  # create_or_find_by! on the unique index: a second person turning it on finds the first one's row, and keeps who did.
  def enable_meeting_helper(by:)
    Household::MeetingHelper.create_with(enabled_by: by).create_or_find_by!(household: self).tap { reset_meeting_helper }
  end

  # Only the switches: the children's marks and drawings are their own and stay (docs/design/meeting-helper.md, Trap 7).
  # Get ready goes with the helper, under the household's lock, so an enable_meeting_prep waiting on it finds the
  # helper gone (docs/design/meeting-prep.md, Models; Trap 8). The lock reloads the household, and its switches with it.
  def disable_meeting_helper
    with_lock do
      Household::MeetingPrep.where(household: self).delete_all
      Household::MeetingHelper.where(household: self).delete_all
    end
  end

  def meeting_helper?
    meeting_helper.present?
  end

  # Checks the helper under the household's lock, the one disable_meeting_helper takes, so Get ready can't be turned on
  # just as the helper is turned off. False, saving nothing, while the helper is off. create_or_find_by! on the unique
  # index, as enable_meeting_helper does, keeps the first person who turned it on.
  def enable_meeting_prep(by:)
    with_lock do
      meeting_helper? && Household::MeetingPrep.create_with(enabled_by: by).create_or_find_by!(household: self)
    end.tap { reset_meeting_prep }
  end

  # Under the same lock, so it can't delete the switch between an enable's failed insert and its lookup of the row it
  # found, which would make that enable raise RecordNotFound.
  def disable_meeting_prep
    with_lock { Household::MeetingPrep.where(household: self).delete_all }
    reset_meeting_prep
  end

  # Both switches: Get ready needs the helper (docs/design/meeting-prep.md, Decisions).
  def meeting_prep?
    meeting_helper? && meeting_prep.present?
  end

  def schedule_family_study(topic: nil, notes: nil, links: [], files: [], **attributes)
    family_studies.build(attributes).tap { it.schedule(topic: topic, notes: notes, links: links, files: files) }
  end

  # The coming week, for every active member, children too, unless nothing's in it. The dedupe key makes a second run
  # for the same week find the first one's (docs/design/notifications.md, The kinds; Trap 1).
  def send_weekly_preview(week_of)
    return if Household::WeeklyPreview.new(self, week_of:).empty?

    active_memberships.includes(:user).each do |membership|
      membership.user.notify(kind: "weekly_preview", household: self, subject: self, data: { week_of: }, dedupe_key: "weekly_preview:#{id}:#{week_of}")
    end
  end

  # Each session three days ahead by the household's own date, not cancelled and with no topic, asks the heads for one.
  def ask_heads_for_study_topics(on: today + 3)
    zone = ActiveSupport::TimeZone[time_zone]
    family_study_sessions.without_topic.where(canceled_at: nil).where(scheduled_at: zone.local(on.year, on.month, on.day)...on.next_day.then { zone.local(it.year, it.month, it.day) })
      .preloaded.each { it.ask_heads_for_topic(on:) }
  end

  # Each go-bag item we have whose use-by date is from today to a month later reminds the heads and adults, once for
  # each date (docs/design/go-bags.md, The use-by reminder). The heads and adults are read once for all the items.
  def remind_about_go_bag_use_by
    items = go_bag_items.use_by_reminder_due(today).to_a
    return if items.none?

    people = memberships.active.where(role: %w[ head adult ]).includes(:user).map(&:user)
    items.each { it.remind_about_use_by_now(household: self, people:) }
  end

  private
    # Each session ahead is rebuilt from its local date and time in the old zone, never shifted by an offset, so a
    # session on the other side of a DST change keeps its time too. recurrence_at moves with it, and so does the slot of
    # any session the generator could build again, which starts from today: then every slot it builds in the new zone
    # is taken (gotcha 21). Past sessions keep their time, even when their slot follows the zone.
    # A slot is rebuilt from its date and the study's time, not its stored time: a study at 2:30 AM has its spring-forward
    # slot at 3:30, which in a zone without that gap the generator builds at 2:30.
    def keep_sessions_at_local_time(from:)
      old_zone, new_zone, now = ActiveSupport::TimeZone[from], ActiveSupport::TimeZone[time_zone], Time.current
      same_local_time = ->(time) { time.in_time_zone(old_zone).then { new_zone.local(it.year, it.month, it.day, it.hour, it.min) } }
      # Zones run at most 14 hours ahead of UTC, so a slot dated today anywhere starts after yesterday began.
      sessions = family_study_sessions.where(scheduled_at: now..).or(family_study_sessions.where(recurrence_at: Date.yesterday.beginning_of_day..))

      moves = sessions.includes(:family_study).filter_map do |session|
        moved, slot_date = {}, session.recurrence_at.in_time_zone(old_zone).to_date
        moved[:scheduled_at] = same_local_time.(session.scheduled_at) if session.scheduled_at >= now
        moved[:recurrence_at] = session.family_study.session_time_on(slot_date, zone: new_zone) if moved.any? || slot_date >= Date.current
        [ session, moved ] if moved.any?
      end

      # Between zones a day apart, a daily study's slot moves onto the next one's, so that one has to move first:
      # the latest first when slots move later, the earliest first when they move earlier.
      moves.sort_by { |session, moved| moved[:recurrence_at] > session.recurrence_at ? -session.recurrence_at.to_f : session.recurrence_at.to_f }
        .each { |session, moved| session.update_columns(moved.merge(updated_at: now)) }
    end

    # Built from the local date and time with zone.local, so a week when daylight saving time changes keeps the
    # wall-clock time (Trap 5). wday puts Sunday at 0; the offset from Monday is (wday - 1) % 7.
    def meeting_in(monday, kind)
      wday, time = self[:"#{kind}_meeting_wday"], self[:"#{kind}_meeting_time"]
      date = monday + (wday - 1) % 7
      Household::Meeting.new(kind:, starts_at: ActiveSupport::TimeZone[time_zone].local(date.year, date.month, date.day, time.hour, time.min))
    end

    def stored_blobs
      attachments = ActiveStorage::Attachment.where(record_type: FamilyStudy::Resource.polymorphic_name, name: "file", record_id: family_study_resources.select(:id))
      ActiveStorage::Blob.where(id: attachments.select(:blob_id))
    end
end
