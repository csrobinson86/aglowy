require "test_helper"

# Turning the meeting helper and Get ready on and off together, as Settings → Children does
# (docs/design/meeting-helper.md, Models; docs/design/meeting-prep.md, The Settings check box; Decisions).
class Household::MeetingHelperSwitchableTest < ActiveSupport::TestCase
  setup do
    @home = households(:home)
  end

  test ":helper_off turns both off, and ignores meeting_prep: true" do
    @home.enable_meeting_helper(by: users(:head))
    @home.enable_meeting_prep(by: users(:head))

    assert_equal :helper_off, @home.switch_meeting_helper(enabled: false, meeting_prep: true, by: users(:spouse))
    assert_not @home.reload.meeting_helper?
    assert_not Household::MeetingPrep.exists?(household: @home)
  end

  test ":helper_and_prep_on records who turned each on, and keeps the first person on a second call" do
    assert_equal :helper_and_prep_on, @home.switch_meeting_helper(enabled: true, meeting_prep: true, by: users(:head))
    assert_equal :helper_and_prep_on, @home.switch_meeting_helper(enabled: true, meeting_prep: true, by: users(:spouse))

    @home.reload
    assert_equal users(:head), @home.meeting_helper.enabled_by
    assert_equal users(:head), @home.meeting_prep.enabled_by
  end

  test ":prep_off leaves the helper on" do
    @home.switch_meeting_helper(enabled: true, meeting_prep: true, by: users(:head))

    assert_equal :prep_off, @home.switch_meeting_helper(enabled: true, meeting_prep: false, by: users(:head))
    assert @home.reload.meeting_helper?
    assert_not @home.meeting_prep?
  end

  test "meeting_prep: false while Get ready is off is :helper_on" do
    assert_equal :helper_on, @home.switch_meeting_helper(enabled: true, meeting_prep: false, by: users(:head))
    assert @home.reload.meeting_helper?
    assert_not @home.meeting_prep?
  end

  # Get ready's box isn't on the page that turns the helper on.
  test "meeting_prep: nil leaves Get ready on when it's on and off when it's off" do
    assert_equal :helper_on, @home.switch_meeting_helper(enabled: true, meeting_prep: nil, by: users(:head))
    assert_not @home.reload.meeting_prep?

    @home.enable_meeting_prep(by: users(:head))
    assert_equal :helper_on, @home.switch_meeting_helper(enabled: true, meeting_prep: nil, by: users(:spouse))
    assert @home.reload.meeting_prep?
  end
end
