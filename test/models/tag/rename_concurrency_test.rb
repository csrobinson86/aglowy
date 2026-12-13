require "test_helper"
require_relative "../../support/unique_race_helper"

# A rename racing a new tag of the same name from another request: the rename's check can't see the new tag yet, so
# it reaches the unique index, and Tag#rename gives the same message as the check (docs/design/tags.md). Each side
# needs its own committed view of the rows, so this test runs outside a transaction.
class Tag::RenameConcurrencyTest < ActiveSupport::TestCase
  include UniqueRaceHelper

  self.use_transactional_tests = false

  # Fixtures are committed in this test, so take away the tag the other request made for the tests that run after it.
  teardown do
    users(:head).tags.where(name: "prayer").delete_all
  end

  test "a rename that races a new tag to the same name reaches the unique index and fails with the same message" do
    tag = tags(:head_ministry)

    renamed = racing(insert: -> { users(:head).tags.find_or_create_by_name!("Prayer") }) { tag.rename("Prayer") }

    assert_not renamed
    assert_equal [ "You already have #prayer." ], tag.errors.full_messages
    assert_equal "ministry", tag.reload.name
  end
end
