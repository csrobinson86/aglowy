# A Spiritual Gem: a scripture reference plus what the person found in it, on a Life and Ministry note.
# The reference isn't personal and stays plain for Bible order; the insight is encrypted.
class MeetingNote::Gem < ApplicationRecord
  belongs_to :meeting_note

  encrypts :insight

  validates :position, presence: true
  validate :scripture_is_a_reference, :meeting_note_is_midweek

  # Keeps the reference as typed and fills the book, chapter and verses from it, or clears them. It accepts what a
  # scripture link accepts (docs/design/scripture-links.md), so "Jude 30" and "Isaiah 41:10, 13" are refused.
  def scripture=(reference)
    super
    parsed = Bible::Reference.parse(reference)
    self.book_number = parsed&.book&.number
    self.chapter = parsed&.chapter
    self.verse_start = parsed&.first_verse
    self.verse_end = parsed&.last_verse
  end

  # The reference written out in full, as the read view shows it: "Phil 4:6, 7" is "Philippians 4:6, 7". Built from the
  # columns without checking them, so a gem saved under the old, looser parser still reads.
  def reference
    Bible::Reference.new(book: Bible::Book.find(book_number), chapter:, first_verse: verse_start, last_verse: verse_end)
  end

  private
    def scripture_is_a_reference
      errors.add(:scripture, "Use a reference like Isaiah 41:10.") unless book_number && chapter
    end

    # Gems are part of the Life and Ministry outline. A check constraint can't see the note's kind, so this is validated only.
    def meeting_note_is_midweek
      errors.add(:meeting_note, "must be a Life and Ministry note") if meeting_note&.weekend?
    end
end
