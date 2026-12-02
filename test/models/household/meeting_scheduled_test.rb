require "test_helper"

# A household's meeting schedule (docs/design/meeting-helper.md, On Household; Household::Meeting; Trap 5). The
# midweek meeting on Thursday and the weekend meeting on Sunday, both at 7:00 PM in Chicago.
class Household::MeetingScheduledTest < ActiveSupport::TestCase
  CHICAGO = ActiveSupport::TimeZone["Central Time (US & Canada)"]

  setup do
    @household = households(:home)
    @household.update!(time_zone: CHICAGO.name)
    assert @household.change_meeting_times(midweek_wday: 4, midweek_time: "19:00", weekend_wday: 0, weekend_time: "19:00")
  end

  test "meeting_in builds a week's midweek meeting on its weekday at its local time" do
    meeting = @household.meeting_in(Date.new(2026, 11, 16), "midweek")

    assert_equal [ "midweek", CHICAGO.local(2026, 11, 19, 19) ], [ meeting.kind, meeting.starts_at ]
  end

  test "a Sunday weekend meeting's week_of is the Monday before" do
    meeting = @household.meeting_in(Date.new(2026, 11, 16), "weekend")

    assert_equal CHICAGO.local(2026, 11, 22, 19), meeting.starts_at
    assert_equal Date.new(2026, 11, 16), meeting.week_of
  end

  # Daylight saving time ends at 2:00 AM on Sunday 1 November 2026 in Chicago.
  test "the week daylight saving time ends keeps 7:00 PM local" do
    meetings = Household::MEETING_KINDS.map { @household.meeting_in(Date.new(2026, 10, 26), it) }

    assert_equal [ CHICAGO.local(2026, 10, 29, 19), CHICAGO.local(2026, 11, 1, 19) ], meetings.map(&:starts_at)
    assert_equal [ Time.utc(2026, 10, 30, 0), Time.utc(2026, 11, 2, 1) ], meetings.map { it.starts_at.utc }
  end
end
