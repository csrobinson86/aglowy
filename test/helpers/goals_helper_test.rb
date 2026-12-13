require "test_helper"

class GoalsHelperTest < ActionView::TestCase
  # goal_audience's "Private" or "Shared with …"; the app's views have every helper.
  include SharingHelper

  setup do
    view_as memberships(:head_in_home)
    # The household in every path, as HouseholdScoped#default_url_options gives it.
    controller.request.path_parameters[:household_id] = households(:home).to_param
  end

  test "goal_finished_text says when it was completed or archived, and by whom" do
    travel_to Time.utc(2026, 11, 15, 12) do
      assert_equal "Completed on October 30 by Sam Spouse.", goal_finished_text(goals(:proverbs))
      assert_equal "Archived on October 1 by Sam Spouse.", goal_finished_text(goals(:songs))

      goals(:proverbs).create_archival!(archived_by: users(:head), created_at: Time.utc(2026, 11, 2, 12))
      assert_equal "Completed on October 30 by Sam Spouse. Archived on November 2 by Hannah Head.", goal_finished_text(goals(:proverbs).reload)
    end
  end

  test "goal_finished_text gives the year when it isn't this year, in the goal's time zone" do
    travel_to Time.utc(2027, 1, 10, 12) do
      assert_equal "Completed on October 30, 2026 by Sam Spouse.", goal_finished_text(goals(:proverbs))
    end

    households(:home).update!(time_zone: "Tokyo")
    travel_to Time.utc(2026, 11, 15, 12) do
      assert_equal "Completed on October 31 by Sam Spouse.", goal_finished_text(goals(:proverbs).reload)
    end

    # Still 2026 in UTC, already 2027 in Tokyo.
    travel_to Time.utc(2026, 12, 31, 20) do
      assert_equal "Completed on October 31, 2026 by Sam Spouse.", goal_finished_text(goals(:proverbs).reload)
    end
  end

  test "a family goal leads back to Family goals" do
    assert_equal "Family goals", goal_list_name(goals(:gospels))
    assert_equal household_goals_path(households(:home)), goal_list_path(goals(:gospels))
    assert_equal household_goals_path(households(:home), status: "archived"), goal_list_path(goals(:gospels), status: "archived")
  end

  test "the viewer's own personal goal leads back to My goals" do
    view_as memberships(:spouse_in_home)

    assert_equal "My goals", goal_list_name(goals(:spouse_bible_reading))
    assert_equal household_my_goals_path(households(:home)), goal_list_path(goals(:spouse_bible_reading))
    assert_equal household_my_goals_path(households(:home), status: "archived"), goal_list_path(goals(:spouse_bible_reading), status: "archived")
  end

  test "someone else's personal goal, shared here, leads back to My goals' Shared tab" do
    goals(:spouse_bible_reading).sharings.create!(household: households(:home))

    assert_equal "My goals", goal_list_name(goals(:spouse_bible_reading))
    assert_equal household_my_goals_path(households(:home), status: "shared"), goal_list_path(goals(:spouse_bible_reading))
  end

  test "goal_meta_line for the owner of a personal goal says who can read it" do
    view_as memberships(:spouse_in_home)
    goal = goals(:spouse_bible_reading)

    assert_equal "Private · Milestone · Target Jan 31, 2027", goal_meta_line(goal)

    goal.sharings.create!(household: households(:home))
    assert_equal "Shared with The Head Family · Milestone · Target Jan 31, 2027", goal_meta_line(goal.reload)
  end

  test "goal_meta_line for a member a personal goal is shared with names its owner" do
    goals(:spouse_bible_reading).sharings.create!(household: households(:home))

    assert_equal "Shared by Sam Spouse · Milestone · Target Jan 31, 2027", goal_meta_line(goals(:spouse_bible_reading))
  end

  test "goal_meta_line for a family goal names who set it" do
    assert_equal "Milestone · Target Mar 31, 2027 · Set by Sam Spouse", goal_meta_line(goals(:gospels))
  end

  private
    def view_as(membership)
      Current.identity = membership.user.identity
      Current.membership = membership
    end

    # policy() in the helpers, with the viewer's membership, as ApplicationController#pundit_user gives it.
    def policy(record) = Pundit.policy!(pundit_user, record)
    def pundit_user = Current.membership
end
