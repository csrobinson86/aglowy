class Household < ApplicationRecord
  include ListeningGamePreparable, MeetingHelperSwitchable, MeetingPrepPreparable, MeetingScheduled, Storable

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

  # The households where it's now that hour, on that weekday (0 is Sunday) if one is given, each in its own zone: the
  # hourly notification jobs ask for theirs (docs/design/notifications.md, Recurring jobs; Trap 2).
  scope :at_local_hour, ->(hour, wday: nil, now: Time.current) do
    zones = ActiveSupport::TimeZone.all.map { now.in_time_zone(it) }.select { it.hour == hour && (wday.nil? || it.wday == wday) }
    where(time_zone: zones.map { it.time_zone.name })
  end

  validates :name, presence: true
  validates :time_zone, inclusion: { in: ActiveSupport::TimeZone.all.map(&:name) }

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
    # session on the other side of a DST change keeps its time too (FamilyStudy::Session#moves_for_zone_change).
    def keep_sessions_at_local_time(from:)
      old_zone, new_zone, now = ActiveSupport::TimeZone[from], ActiveSupport::TimeZone[time_zone], Time.current
      moves = family_study_sessions.movable_by_zone_change(now).includes(:family_study)
        .map { [ it, it.moves_for_zone_change(old_zone, new_zone, now:) ] }.reject { |_, moved| moved.empty? }

      in_moving_order(moves).each { |session, moved| session.update_columns(moved.merge(updated_at: now)) }
    end

    # Between zones a day apart, a daily study's slot moves onto the next one's, so that one has to move first:
    # the latest first when slots move later, the earliest first when they move earlier.
    def in_moving_order(moves)
      moves.sort_by { |session, moved| moved[:recurrence_at] > session.recurrence_at ? -session.recurrence_at.to_f : session.recurrence_at.to_f }
    end
end
