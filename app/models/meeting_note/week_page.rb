# The Meeting notes tab's earlier notes, a week at a time (docs/design/notes.md, Earlier, a week at a time): a Page
# over the distinct weeks before this week, newest first, then those weeks' notes in one query.
class MeetingNote::WeekPage
  WEEKS = 12

  delegate :number, :previous?, :next?, to: :@page

  # notes are the person's, already narrowed by the list's filters; before is this week's Monday.
  def initialize(notes, before:, number:)
    @notes = notes.where(week_of: ...before)
    @page = Page.new(@notes.weeks, number:, size: WEEKS)
  end

  # week_of => that week's notes, Life and Ministry first, newest week first.
  def weeks
    @weeks ||= @notes.where(week_of: @page.records.map(&:week_of)).includes(:gems, parts: :rich_text_notes).in_week_order.group_by(&:week_of)
  end

  def any?
    @page.records.any?
  end
end
