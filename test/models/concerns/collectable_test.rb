require "test_helper"

# Collectable (docs/design/personal-study.md, Collection): notes and studies narrowed to one of the person's collections.
class CollectableTest < ActiveSupport::TestCase
  test "in_collection narrows notes and studies to the collection" do
    assert_equal [ personal_notes(:head_daniel) ], users(:head).personal_notes.in_collection(collections(:head_quick_references)).to_a
    assert_equal [ personal_studies(:head_kindness) ], users(:head).personal_studies.in_collection(collections(:head_talks)).to_a
  end

  test "in_collection with nil is none, not every note or study" do
    assert_empty users(:head).personal_notes.in_collection(nil)
    assert_empty users(:head).personal_studies.in_collection(nil)
  end
end
