require "test_helper"

# Whether and how much a person may use AI (docs/design/ai.md, First use; safety measure 9).
class User::AiLimitedTest < ActiveSupport::TestCase
  setup do
    @head = users(:head)
  end

  test "ai_uses_left_today counts each per-person purpose's own uses against its own limit" do
    2.times { use("personal_study") }
    use("meeting_part")
    use("family_study_draft")

    assert_equal 28, @head.ai_uses_left_today("personal_study")
    assert_equal 14, @head.ai_uses_left_today("meeting_part")
    assert_equal 3, @head.ai_uses_left_today("daily_brief")
    assert_equal 30, users(:spouse).ai_uses_left_today("personal_study"), "another person's uses aren't theirs"
  end

  test "ai_uses_left_today never goes below zero" do
    4.times { use("daily_brief") }

    assert_equal 0, @head.ai_uses_left_today("daily_brief")
  end

  test "ai_uses_left_today starts again at midnight in the person's own zone" do
    @head.update!(time_zone: "Auckland")
    auckland = ActiveSupport::TimeZone["Auckland"]

    travel_to(auckland.local(2026, 11, 16, 23, 30)) { use("meeting_part") }

    travel_to(auckland.local(2026, 11, 16, 23, 59)) { assert_equal 14, @head.ai_uses_left_today("meeting_part") }
    travel_to(auckland.local(2026, 11, 17, 0, 5)) { assert_equal 15, @head.ai_uses_left_today("meeting_part") }
  end

  test "ai_uses_left_today with no zone of their own starts again at their oldest active household's midnight, else UTC's" do
    households(:home).update!(time_zone: "Pacific Time (US & Canada)")
    households(:parents).update!(time_zone: "Tokyo")
    memberships(:head_in_home).update_column(:created_at, 2.years.ago)
    memberships(:head_in_parents).update_column(:created_at, 1.year.ago)
    los_angeles = ActiveSupport::TimeZone["Pacific Time (US & Canada)"]

    travel_to(los_angeles.local(2026, 11, 16, 6)) { use("daily_brief") }

    # 5:30pm in Los Angeles is past midnight in Tokyo and in UTC, but not in the oldest active household.
    travel_to(los_angeles.local(2026, 11, 16, 17, 30)) { assert_equal 2, @head.ai_uses_left_today("daily_brief") }
    travel_to(los_angeles.local(2026, 11, 17, 0, 5)) { assert_equal 3, @head.ai_uses_left_today("daily_brief") }

    memberships(:head_in_home).update_column(:active, false)
    memberships(:head_in_parents).update_column(:active, false)

    travel_to(los_angeles.local(2026, 11, 16, 15, 55)) { assert_equal 2, @head.reload.ai_uses_left_today("daily_brief"), "before UTC's midnight" }
    travel_to(los_angeles.local(2026, 11, 16, 16, 5)) { assert_equal 3, @head.ai_uses_left_today("daily_brief"), "after UTC's midnight" }
  end

  # Family study drafts count per household, by status (household.family_study_drafts.left_today).
  test "ai_uses_left_today raises for a purpose that isn't counted per person from its uses" do
    assert_raises(ArgumentError) { @head.ai_uses_left_today("family_study_draft") }
  end

  test "accepted_ai_terms? is false with no acceptance" do
    assert_not users(:head).accepted_ai_terms?
  end

  test "accepted_ai_terms? is false with only an older version accepted" do
    Ai::Acceptance.create!(user: users(:head), version: Rails.configuration.x.ai.terms_version - 1, understood: "1")

    assert_not users(:head).accepted_ai_terms?
  end

  test "accepted_ai_terms? is true at the current version" do
    Ai::Acceptance.create!(user: users(:head), version: Rails.configuration.x.ai.terms_version, understood: "1")

    assert_predicate users(:head), :accepted_ai_terms?
  end

  test "may_ask_study_ai? for a child with a grant in one of two households" do
    Membership.create!(household: households(:parents), user: users(:eli), role: :child)
    assert_not users(:eli).may_ask_study_ai?

    memberships(:eli_in_home).grant_study_ai(by: users(:head))

    assert users(:eli).reload.may_ask_study_ai?
  end

  # Meeting parts with AI (docs/design/meeting-parts.md, Who can do what): parts are personal, so any household counts.
  test "may_prepare_parts_with_ai? for a head and an adult, not a child, and a child here who is an adult elsewhere" do
    assert users(:head).may_prepare_parts_with_ai?
    assert users(:spouse).may_prepare_parts_with_ai?
    assert_not users(:eli).may_prepare_parts_with_ai?
    assert_not users(:former).may_prepare_parts_with_ai?, "an adult who left has no active seat"

    Membership.create!(household: households(:parents), user: users(:eli), role: :adult)

    assert users(:eli).may_prepare_parts_with_ai?
  end

  test "may_have_daily_brief? for a head and an adult, not a child, and a child here who is an adult elsewhere" do
    assert users(:head).may_have_daily_brief?
    assert users(:spouse).may_have_daily_brief?
    assert_not users(:eli).may_have_daily_brief?
    assert_not users(:former).may_have_daily_brief?, "an adult who left has no active seat"

    Membership.create!(household: households(:parents), user: users(:eli), role: :adult)

    assert users(:eli).may_have_daily_brief?
  end

  private
    def use(purpose)
      Ai::Use.create!(user: @head, purpose:)
    end
end
