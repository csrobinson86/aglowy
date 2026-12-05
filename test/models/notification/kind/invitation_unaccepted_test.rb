require "test_helper"

# Who is offered invitation_unaccepted: heads and adults can both invite (docs/design/notifications.md, The kinds).
class Notification::Kind::InvitationUnacceptedTest < ActiveSupport::TestCase
  test "offered to a head and an adult, and not to someone who is a child everywhere or whose adult seat is inactive" do
    kind = Notification::Kind::InvitationUnaccepted.new(nil)

    assert kind.offered_to?(users(:head))
    assert kind.offered_to?(users(:spouse))
    assert_not kind.offered_to?(users(:eli))
    assert_not kind.offered_to?(users(:former))
  end
end
