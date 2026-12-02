# A household's meeting schedule: the midweek and weekend meetings' days and wall-clock times, and the meetings built
# from them in the household's zone (docs/design/meeting-helper.md, On Household; Household::Meeting).
module Household::MeetingScheduled
  extend ActiveSupport::Concern

  MEETING_KINDS = %w[ midweek weekend ].freeze
  MEETING_TIME_ATTRIBUTES = %i[ midweek_meeting_wday midweek_meeting_time weekend_meeting_wday weekend_meeting_time ].freeze

  included do
    # Meeting times are wall-clock times in the household's own zone, never converted through the app's.
    self.skip_time_zone_conversion_for_attributes = %i[ midweek_meeting_time weekend_meeting_time ]

    validates :midweek_meeting_wday, :weekend_meeting_wday, inclusion: { in: 0..6 }, allow_nil: true
    # The database holds them all-or-none; the form asks for all four (docs/design/meeting-helper.md, Pages).
    validates(*MEETING_TIME_ATTRIBUTES, presence: true, on: :meeting_times)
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

  # The week's meeting of +kind+, from the week's Monday; the Preparable concerns build a week's meeting with it. Built
  # from the local date and time with zone.local, so a week when daylight saving time changes keeps the wall-clock time
  # (Trap 5). wday puts Sunday at 0; the offset from Monday is (wday - 1) % 7.
  def meeting_in(week_of, kind)
    wday, time = self[:"#{kind}_meeting_wday"], self[:"#{kind}_meeting_time"]
    date = week_of + (wday - 1) % 7
    Household::Meeting.new(kind:, starts_at: ActiveSupport::TimeZone[time_zone].local(date.year, date.month, date.day, time.hour, time.min))
  end
end
