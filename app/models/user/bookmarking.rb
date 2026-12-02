# A person's bookmarks: the pages and scriptures Aglowy showed them that they kept (docs/design/bookmarks.md, User).
module User::Bookmarking
  extend ActiveSupport::Concern

  included do
    # Before their studies and notes, which would otherwise nullify each one first. User includes this above its
    # associations, so it stays first.
    has_many :bookmarks, dependent: :delete_all
  end

  # Their bookmark for a page or a scripture, or nil (docs/design/bookmarks.md, User). A URL is normalized as saving
  # would, so one Bookmark refuses finds nothing.
  def bookmark_for(url: nil, scripture: nil)
    key = url ? { url: Bookmark.normalize_value_for(:url, url) } : { scripture: }
    bookmarks.find_by(key) if key.values.first
  end

  # Everything they've bookmarked, in one query, for a page with many bookmark buttons to pass to each: each key (a
  # normalized URL or a scripture id) with its bookmark's id, so a filled button can remove it. include? reads it like
  # a Set.
  def bookmarked
    bookmarks.pluck(:url, :scripture, :id).to_h { |url, scripture, id| [ url || scripture, id ] }
  end

  # Finds or saves their bookmark for a page or a scripture the source showed them. A page's title comes from the
  # source's own sources, never from a form, and a page that isn't among them is refused, as is a scripture that isn't
  # in its scripture_references: a bookmark only ever holds a link Aglowy showed (docs/design/bookmarks.md, Traps). The
  # unique index settles two saves at once.
  def bookmark(source:, url: nil, scripture: nil)
    return bookmark_scripture(scripture, source:) if scripture

    url = Bookmark.normalize_value_for(:url, url)
    # Only a study has pages: a note's links are scriptures, so a page posted with a note is refused.
    page = source.try(:sources)&.find { Bookmark.normalize_value_for(:url, it["url"]) == url } if url

    if page
      bookmarks.create_or_find_by(url:) do |bookmark|
        bookmark.title = page["title"].presence&.truncate(Bookmark::TITLE_MAX)
        bookmark.source = source
      end
    else
      bookmarks.new(url:, source:).tap { it.errors.add(:url, "isn't one of the pages in this study") }
    end
  end

  private
    def bookmark_scripture(scripture, source:)
      id = Bookmark.normalize_value_for(:scripture, scripture)

      if source.scripture_references.any? { it.id == id }
        bookmarks.create_or_find_by(scripture: id) { it.source = source }
      else
        bookmarks.new(scripture:, source:).tap { it.errors.add(:scripture, "isn't one of the scriptures in this study or note") }
      end
    end
end
