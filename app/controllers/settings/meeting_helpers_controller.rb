# Settings → Children: heads and adults turn the meeting helper for children on or off, and Get ready with it
# (docs/design/meeting-helper.md, Pages; docs/design/meeting-prep.md, The Settings check box).
class Settings::MeetingHelpersController < ApplicationController
  include HouseholdScoped

  # What each outcome of household.switch_meeting_helper tells the person.
  NOTICES = {
    helper_off: "Meeting helper turned off.",
    helper_and_prep_on: "Meeting helper and Get ready cards turned on.",
    prep_off: "Get ready cards turned off.",
    helper_on: "Meeting helper turned on."
  }.freeze

  def update
    authorize Current.household, :manage_meetings?

    outcome = Current.household.switch_meeting_helper(enabled: ticked?(:enabled), meeting_prep: meeting_prep_box, by: Current.user)
    redirect_to household_settings_children_path, notice: NOTICES.fetch(outcome)
  end

  private
    # Get ready's box shows only while the helper is on, so the page that turns the helper on has none: nil then.
    def meeting_prep_box
      { "1" => true, "0" => false }[switches[:meeting_prep]]
    end

    # A check box sends "1", and its hidden field "0" when it's unticked.
    def ticked?(box)
      switches[box] == "1"
    end

    def switches
      @switches ||= params.expect(meeting_helper: [ :enabled, :meeting_prep ])
    end
end
