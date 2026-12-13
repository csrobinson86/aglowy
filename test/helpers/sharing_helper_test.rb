require "test_helper"

# "Private" or "Shared with <households>" for anything Shareable (story #489).
class SharingHelperTest < ActionView::TestCase
  test "a meeting note: Private, then every household it's shared with, in name order" do
    note = meeting_notes(:head_midweek)
    assert_equal "Private", sharing_label(note)

    note.sharings.create!(household: households(:home))
    assert_equal "Shared with The Head Family", sharing_label(note.reload)

    note.sharings.create!(household: households(:parents))
    assert_equal "Shared with The Grandparent Family and The Head Family", sharing_label(note.reload)
  end

  test "a meeting part and a personal goal read the same way" do
    [ meeting_parts(:head_conversation), goals(:spouse_bible_reading) ].each do |shareable|
      assert_equal "Private", sharing_label(shareable)

      shareable.sharings.create!(household: households(:home))
      assert_equal "Shared with The Head Family", sharing_label(shareable.reload)

      shareable.sharings.create!(household: households(:parents))
      assert_equal "Shared with The Grandparent Family and The Head Family", sharing_label(shareable.reload)
    end
  end
end
