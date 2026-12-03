require "test_helper"

# The Meeting notes tab's earlier notes, a week at a time (docs/design/notes.md, Earlier, a week at a time).
class MeetingNote::WeekPageTest < ActiveSupport::TestCase
  test "only weeks before before are on it, so this week's notes aren't" do
    this_week = users(:head).start_meeting_note(kind: "midweek", week_of: Date.new(2026, 11, 16))
    earlier = users(:head).start_meeting_note(kind: "midweek", week_of: Date.new(2026, 11, 9))

    assert_equal({ Date.new(2026, 11, 9) => [ earlier ] }, week_page.weeks)
    assert_not_includes week_page.weeks.values.flatten, this_week
  end

  test "12 weeks a page, with next? on the first page and previous? on the second" do
    weeks = (0..12).map { Date.new(2026, 11, 9) - it.weeks }
    weeks.each { users(:head).start_meeting_note(kind: "midweek", week_of: it) }

    first = week_page
    assert_equal weeks.first(12), first.weeks.keys
    assert first.next?
    assert_not first.previous?

    second = week_page(number: 2)
    assert_equal 2, second.number
    assert_equal [ weeks.last ], second.weeks.keys
    assert second.previous?
    assert_not second.next?
  end

  test "a week with both notes is one row, Life and Ministry first" do
    weekend = users(:head).start_meeting_note(kind: "weekend", week_of: Date.new(2026, 11, 9))
    midweek = users(:head).start_meeting_note(kind: "midweek", week_of: Date.new(2026, 11, 9))

    assert_equal({ Date.new(2026, 11, 9) => [ midweek, weekend ] }, week_page.weeks)
  end

  test "a week's notes stay together when the page's 12 weeks hold more than 12 notes" do
    weeks = (0..11).map { Date.new(2026, 11, 9) - it.weeks }
    weeks.each { |week| %w[ midweek weekend ].each { users(:head).start_meeting_note(kind: it, week_of: week) } }

    page = week_page
    assert_equal weeks, page.weeks.keys
    assert page.weeks.values.all? { it.size == 2 }
    assert_not page.next?
  end

  test "a number past the end has no weeks" do
    users(:head).start_meeting_note(kind: "midweek", week_of: Date.new(2026, 11, 9))

    page = week_page(number: 2)
    assert_not page.any?
    assert_empty page.weeks
  end

  test "weeks queries the notes once however often it's read" do
    users(:head).start_meeting_note(kind: "midweek", week_of: Date.new(2026, 11, 9))
    page = week_page
    assert page.any?

    # The page's weeks are read above, so only the notes query is left; the gems and parts preloads read other tables.
    # Uncached, so a repeat that the query cache would answer still counts.
    ActiveRecord::Base.uncached do
      assert_queries_match(/FROM "meeting_notes"/, count: 1) { 3.times { page.weeks } }
    end
  end

  private
    def week_page(number: 1)
      MeetingNote::WeekPage.new(users(:head).meeting_notes, before: Date.new(2026, 11, 16), number:)
    end
end
