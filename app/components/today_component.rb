# frozen_string_literal: true

# Today at the top of Home's Mine column (docs/design/calendar.md, Today on Home; frame home-today.png): the viewer's own
# times with their done boxes, and the household's meetings, study sessions and events, drawn as on the calendar, with
# meeting parts, the viewer's own and those shared here. Never another member's shared time. Marking a time done replaces its card here as on the calendar, by the same id.
class TodayComponent < ApplicationComponent
  attr_reader :household, :today, :meeting_helper, :manage_events, :title

  # meeting_helper: today's meeting opens Today's meeting (a child with the helper on). manage_events: a household
  # event opens its edit dialog (heads and adults). title: "Today in Aglowy" beside the daily brief's sections. today: the household's, except on the brief, which is the person's own day (the story, #303).
  def initialize(household:, viewer:, meeting_helper:, manage_events:, title: "Today", today: household.today)
    @household = household
    @today = today
    @calendar = Household::Calendar.new(household, viewer:, range: today..today, hide: %w[ shared_times ])
    @meeting_helper = meeting_helper
    @manage_events = manage_events
    @title = title
  end

  def items
    @items ||= @calendar.items_on(today)
  end
end
