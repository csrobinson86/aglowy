# Everything on a household's calendar for a range of dates in its zone, as Items in order of start
# (docs/design/calendar.md, How a calendar is put together). Nothing is stored: each source is asked for the range.
# The sources are meetings, family studies, household events, the viewer's own times and other members' shared times,
# converted from their zones (Trap 2), and meeting parts; hide leaves a group out without asking it.
class Household::Calendar
  GROUPS = { "meetings" => "Meetings", "family_studies" => "Family studies", "assemblies" => "Assemblies and special events",
             "field_service" => "Field service", "other_events" => "Other events" }.freeze
  # The first of the "Times" groups under them; then one per member who shares (time_groups).
  TIME_GROUPS = { "my_times" => "My times" }.freeze
  # Which Show group each household event kind is in.
  EVENT_GROUPS = { "circuit_assembly" => "assemblies", "regional_convention" => "assemblies", "co_visit" => "assemblies",
                   "memorial" => "assemblies", "field_service" => "field_service", "other" => "other_events" }.freeze

  attr_reader :household, :viewer, :range

  def initialize(household, viewer:, range:, hide: [])
    @household = household
    @viewer = viewer
    @range = range
    @hide = hide
  end

  # Stable on a tie, so a part at its meeting's time comes just after the meeting.
  def items
    @items ||= [ *meetings, *meeting_parts, *studies, *events, *my_times, *shared_times ].sort_by.with_index { |item, index| [ item.starts_at, index ] }
  end

  # "My times", then "<First name>'s times" for each other member who shares their times here, keyed by their id.
  def time_groups
    TIME_GROUPS.merge(members_sharing.to_h { [ shared_group(it), "#{it.first_name}'s times" ] })
  end

  def group_keys
    GROUPS.keys + time_groups.keys
  end

  # The groups asked to be hidden that the page has, for its links.
  def hidden
    @hide & group_keys
  end

  def items_on(date)
    items.select { it.on?(date) }
  end

  # The week draws these as a band across the days they span, and the rest as cards under each day.
  def all_day_items
    items.select(&:all_day)
  end

  # The month draws them as a bar in each week row they fall in.
  def all_day_items_in(days)
    all_day_items.select { it.dates.overlap?(days.first..days.last) }
  end

  def timed_items_on(date)
    items_on(date).reject(&:all_day)
  end

  # No meeting times, no studies and no events: the page offers to set them up (docs/design/calendar.md, The page).
  def nothing_planned?
    !household.meeting_times_set? && household.family_studies.none? && household.events.none?
  end

  # The page is drawn in the household's zone, so a person whose profile is in another zone is told.
  def viewer_in_another_zone?
    viewer.time_zone.present? && viewer.time_zone != household.time_zone
  end

  # "Central Time (US & Canada)" reads as "Central Time".
  def zone_name
    household.time_zone.sub(/ \(.*\)\z/, "")
  end

  private
    def shown?(group)
      !group.in?(@hide)
    end

    def meetings
      return [] unless shown?("meetings")

      household.meetings_between(range).map { Item.from_meeting(it) }
    end

    # The viewer's own parts and the parts other members share here, one query each, drawn with the meetings and hidden
    # with them (docs/design/meeting-parts.md, On the calendar and the meeting note). hide "meeting_parts" leaves them out
    # and keeps the meetings, as the phone feed does.
    def meeting_parts
      return [] unless shown?("meetings") && shown?("meeting_parts")

      shared = MeetingPart.shared_with(household).where.not(user: viewer).eager_load(:user)
      [ viewer.meeting_parts, shared ].flat_map { it.where(meeting_on: range).to_a }.map { Item.from_meeting_part(it, household:, viewer:) }
    end

    def studies
      return [] unless shown?("family_studies")

      household.family_studies.occurrences_between(range, zone:).map { Item.from_session(it) }
    end

    # One query for the kinds shown; each event's occurrences are expanded in Ruby (Trap 6).
    def events
      kinds = EVENT_GROUPS.select { |_, group| shown?(group) }.keys
      return [] if kinds.empty?

      household.events.preloaded.where(kind: kinds).flat_map do |event|
        event.occurrences_between(range).map { Item.from_event(event, it) }
      end
    end

    def my_times
      return [] unless shown?("my_times")

      viewer.personal_times.includes(:opens).occurring_between(instants).map { Item.from_time(it, household:) }
    end

    # Other members' times shared with this household, never the viewer's, in one query for the members shown.
    # hide "shared_times" leaves them all out without asking, as Today on Home does.
    def shared_times
      return [] unless shown?("shared_times")

      members = members_sharing.select { shown?(shared_group(it)) }
      return [] if members.empty?

      PersonalTime.where(user: members).includes(:user).occurring_between(instants).map { Item.from_shared_time(it, household:) }
    end

    def members_sharing
      @members_sharing ||= household.members_sharing_times.where.not(id: viewer.id).order(:name, :id).to_a
    end

    def shared_group(member)
      "times_#{member.id}"
    end

    def zone
      ActiveSupport::TimeZone[household.time_zone]
    end

    # The range's days as instants in the household's zone, so a time from another zone lands on the day it shows on.
    def instants
      zone.local(range.first.year, range.first.month, range.first.day)...range.last.next_day.then { zone.local(it.year, it.month, it.day) }
    end
end
