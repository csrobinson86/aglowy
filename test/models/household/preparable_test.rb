require "test_helper"

# Household::Preparable (docs/design/listening-game.md, The weekly research job): Get ready and the listening game share
# the owner, daily limit, claim and failure rules, and each run's owner is the person who turned its own feature on.
class Household::PreparableTest < ActiveSupport::TestCase
  PROVIDER = "https://api.anthropic.com/v1/messages".freeze
  WEEK = Date.new(2026, 11, 16)

  # Two adults turn the features on, so neither owner is the head the role order would pick.
  setup do
    travel_to Time.utc(2026, 11, 16, 3)
    @household = households(:home)
    @household.change_meeting_times(midweek_wday: 2, midweek_time: "19:00", weekend_wday: 0, weekend_time: "10:00")
    Membership.create!(household: @household, user: users(:grandparent), role: :adult)
    @household.enable_meeting_helper(by: users(:spouse))
    @household.enable_meeting_prep(by: users(:grandparent))
    [ users(:head), users(:spouse), users(:grandparent) ].each { it.accept_ai_terms(understood: true) }
  end

  test "each feature's run belongs to the adult who turned it on" do
    assert @household.listening_game_owner?
    assert @household.meeting_prep_owner?

    assert_equal users(:spouse), prepare("listening_game").chat.user
    assert_equal users(:grandparent), prepare("meeting_prep").chat.user
  end

  private
    def prepare(feature)
      stub_request(:post, PROVIDER).to_return(status: 200, body: file_fixture("ai/#{feature}.json").read, headers: { "Content-Type" => "application/json" })
      @household.public_send(:"prepare_#{feature}", WEEK)
    end
end
