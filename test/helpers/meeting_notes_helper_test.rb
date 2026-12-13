require "test_helper"

class MeetingNotesHelperTest < ActionView::TestCase
  test "meeting_week_label gives the seven days, across a month and a year too, long and short" do
    assert_equal "Week of November 9–15", meeting_week_label(Date.new(2026, 11, 9))
    assert_equal "Nov 9–15", meeting_week_label(Date.new(2026, 11, 9), short: true)

    assert_equal "Week of October 26 – November 1", meeting_week_label(Date.new(2026, 10, 26))
    assert_equal "Oct 26 – Nov 1", meeting_week_label(Date.new(2026, 10, 26), short: true)

    assert_equal "Week of December 28 – January 3", meeting_week_label(Date.new(2026, 12, 28))
    assert_equal "Dec 28 – Jan 3", meeting_week_label(Date.new(2026, 12, 28), short: true)
  end

  test "meeting_note_insight escapes the insight, keeps each line break and drops the blank lines around it" do
    insight = meeting_note_insight("\n<b>One</b>\r\nTwo\n\nThree\n\n")

    assert_equal "&lt;b&gt;One&lt;/b&gt;<br>Two<br><br>Three", insight
    assert_predicate insight, :html_safe?
  end

  test "meeting_note_summary says a note is not started, has nothing yet, or counts its gems and filled parts" do
    note = meeting_notes(:head_midweek)

    assert_equal "Not started", meeting_note_summary(MeetingNote.new(user: users(:head), kind: "midweek", week_of: Date.new(2026, 11, 23)))
    assert_equal "2 gems, 2 parts with notes", meeting_note_summary(note)

    note.gems.destroy_all
    assert_equal "2 parts with notes", meeting_note_summary(note.reload)

    meeting_note_parts(:head_congregation_bible_study).update!(notes: nil)
    assert_equal "1 part with notes", meeting_note_summary(note.reload)

    meeting_note_parts(:head_talk).update!(title: nil, notes: nil)
    assert_equal "Nothing written yet", meeting_note_summary(note.reload)

    note.gems.create!(scripture: "Isaiah 41:10", position: 1)
    assert_equal "1 gem", meeting_note_summary(note.reload)
  end
end
