require "test_helper"
require_relative "../../support/unique_race_helper"

# A rename racing a new collection of the same name from another request: the rename's uniqueness check can't see the
# new collection yet, so it reaches the unique index, and Collection#revise gives the same error as the check
# (docs/design/personal-study.md, Collection). Each side needs its own committed view of the rows, so this test runs
# outside a transaction.
class Collection::ReviseConcurrencyTest < ActiveSupport::TestCase
  include UniqueRaceHelper

  self.use_transactional_tests = false

  # Fixtures are committed in this test, so take away the collection the other request made for the tests that run
  # after it.
  teardown do
    users(:head).collections.where(name: "Hymns").delete_all
  end

  test "a rename that races a new collection to the same name reaches the unique index and fails with the same error" do
    collection = collections(:head_talks)

    revised = racing(insert: -> { users(:head).collections.create!(name: "Hymns", position: 99) }) { collection.revise(name: "Hymns") }

    assert_not revised
    assert_equal [ "Name has already been taken" ], collection.errors.full_messages
    assert_equal "Preparing a talk", collection.reload.name
  end
end
