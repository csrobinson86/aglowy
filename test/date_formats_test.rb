require "test_helper"

# The named date and time formats in config/locales/en.yml (story #488). 5 November has a one-digit day, so a format
# that zero-pads would show it. Every shape is under date.formats and time.formats both.
class DateFormatsTest < ActiveSupport::TestCase
  DATE = Date.new(2026, 11, 5)
  TIME = Time.utc(2026, 11, 5, 19, 30)

  SHAPES = {
    weekday: "Thursday",
    short_weekday: "Thu",
    short_weekday_day: "Thu 5",
    short_month: "Nov",
    month_day: "November 5",
    short_month_day: "Nov 5",
    day_year: "5, 2026",
    month_day_year: "November 5, 2026",
    short_month_day_year: "Nov 5, 2026",
    month_year: "November 2026",
    weekday_month_day: "Thursday, November 5",
    next_card: "Thursday, Nov 5"
  }.freeze

  test "each shape writes a Date and a Time the same way, with no padding" do
    SHAPES.each do |name, expected|
      assert_equal expected, I18n.l(DATE, format: name), "date.formats.#{name}"
      assert_equal expected, I18n.l(TIME, format: name), "time.formats.#{name}"
    end
  end

  test "a Date's short and long don't pad the day as Rails' own do" do
    assert_equal "Nov 5", I18n.l(DATE, format: :short)
    assert_equal "November 5, 2026", I18n.l(DATE, format: :long)
  end

  test "a Time's clock and session formats" do
    assert_equal "7:30 PM", I18n.l(TIME, format: :clock_with_meridiem)
    assert_equal "7:30", I18n.l(TIME, format: :clock)
    assert_equal "Thu, Nov 5 · 7:30 PM", I18n.l(TIME, format: :session)
    assert_equal "Thursday, November 5, 2026", I18n.l(TIME, format: :session_day)
    assert_equal "Thu, Nov 5", I18n.l(TIME, format: :step_study)
  end

  test "the feature names the shapes replaced are gone" do
    assert_not I18n.exists?("time.formats.next_session")
    assert_not I18n.exists?("time.formats.session_breadcrumb")
  end
end
