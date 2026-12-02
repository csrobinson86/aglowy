# The household's two feature switches, the meeting helper for children and Get ready, which only goes with the helper
# (docs/design/meeting-helper.md, Models: Household::MeetingHelper; docs/design/meeting-prep.md, Models; Decisions).
module Household::MeetingHelperSwitchable
  extend ActiveSupport::Concern

  included do
    has_one :meeting_helper, dependent: :delete
    has_one :meeting_prep, dependent: :delete
  end

  # Both switches as Settings → Children saves them, returning which of four things happened (docs/design/meeting-prep.md,
  # The Settings check box). Turning the helper off turns both off. meeting_prep is nil when Get ready's box wasn't on
  # the page, as on the page that turns the helper on, which leaves Get ready as it is. :helper_on also covers an
  # enable_meeting_prep that found the helper turned off under the lock. Here meeting_prep is the box, not the switch:
  # read the switch with meeting_prep?.
  def switch_meeting_helper(enabled:, meeting_prep:, by:)
    return disable_meeting_helper.then { :helper_off } unless enabled

    enable_meeting_helper(by:)
    if meeting_prep && enable_meeting_prep(by:)
      :helper_and_prep_on
    elsif meeting_prep == false && meeting_prep?
      disable_meeting_prep
      :prep_off
    else
      :helper_on
    end
  end

  # create_or_find_by! on the unique index: a second person turning it on finds the first one's row, and keeps who did.
  def enable_meeting_helper(by:)
    Household::MeetingHelper.create_with(enabled_by: by).create_or_find_by!(household: self).tap { reset_meeting_helper }
  end

  # Only the switches: the children's marks and drawings are their own and stay (docs/design/meeting-helper.md, Trap 7).
  # Get ready goes with the helper, under the household's lock, so an enable_meeting_prep waiting on it finds the
  # helper gone (docs/design/meeting-prep.md, Models; Trap 8). The lock reloads the household, and its switches with it.
  def disable_meeting_helper
    with_lock do
      Household::MeetingPrep.where(household: self).delete_all
      Household::MeetingHelper.where(household: self).delete_all
    end
  end

  def meeting_helper?
    meeting_helper.present?
  end

  # Checks the helper under the household's lock, the one disable_meeting_helper takes, so Get ready can't be turned on
  # just as the helper is turned off. False, saving nothing, while the helper is off. create_or_find_by! on the unique
  # index, as enable_meeting_helper does, keeps the first person who turned it on.
  def enable_meeting_prep(by:)
    with_lock do
      meeting_helper? && Household::MeetingPrep.create_with(enabled_by: by).create_or_find_by!(household: self)
    end.tap { reset_meeting_prep }
  end

  # Under the same lock, so it can't delete the switch between an enable's failed insert and its lookup of the row it
  # found, which would make that enable raise RecordNotFound.
  def disable_meeting_prep
    with_lock { Household::MeetingPrep.where(household: self).delete_all }
    reset_meeting_prep
  end

  # Both switches: Get ready needs the helper (docs/design/meeting-prep.md, Decisions).
  def meeting_prep?
    meeting_helper? && meeting_prep.present?
  end
end
