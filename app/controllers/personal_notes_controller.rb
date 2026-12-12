# A person's own notes. They're the same in every household the person belongs to, so they're reached through
# Current.user, never Current.household or an id alone (docs/design/notes.md, Pages and routes). A collection id from
# the form is looked up through Current.user.collections, so another person's is a 404.
class PersonalNotesController < ApplicationController
  include HouseholdScoped
  include TagFiltered
  include CollectionFiltered

  before_action :set_personal_note, only: %i[ show edit update destroy ]

  PAGE_SIZE = 50

  # ?collection=, ?tag= and ?color= narrow the list, and ?q= searches titles, collection names and tag names. A
  # collection that isn't one of the person's for notes, like an unknown tag, filters the list to nothing; a color
  # that isn't on the filter is ignored. Pinned notes come first, under Pinned, on the first page only, and the filters
  # narrow them too. The rest are 50 a page, newest first (docs/design/notes.md, The list).
  def index
    authorize PersonalNote
    @collections = Current.user.collections.for_notes.with_personal_notes_count.positioned
    @tags = Current.user.tags.with_taggings_count.order(:name)
    @color = params[:color].presence_in(PersonalNote::FILTER_COLORS)
    notes = tagged(of_color(searched(in_collection(Current.user.personal_notes, @collections)))).preloaded
    @filters = { collection: @collection_id, tag: @tag_name, color: @color, q: @query }.compact
    @total_count = Current.user.personal_notes.count
    @page = Page.new(notes.unpinned.recent_first, number: params[:page], size: PAGE_SIZE)
    # Deleting or pinning the last note on a later page leaves a page that's now empty: show the last one with notes.
    return redirect_to household_personal_notes_path(**@filters, page: (@page.last_number if @page.last_number > 1)) if @page.past_the_end?

    @pinned_notes = @page.previous? ? [] : notes.pinned.load
  end

  # ?title= fills the title, as the daily brief's "Write a note about today" does with the date. Nothing is saved until
  # the person saves the note.
  def new
    @personal_note = Current.user.personal_notes.new(title: params[:title], collection: Current.user.collections.for_notes.find_by(id: params[:collection]))
    authorize @personal_note
  end

  # References typed in the body are linked on save, as on every save. The tags New note's editor showed are saved with
  # it, all or nothing, and a refused save shows them again as typed (docs/design/notes.md, A note: Tags on a new note).
  def create
    attributes = note_attributes
    @tag_names = attributes.delete(:tag_names) || []
    @personal_note = Current.user.personal_notes.new(attributes)
    authorize @personal_note
    @personal_note.link_scriptures

    if @personal_note.save_with_tags(@tag_names)
      redirect_to household_personal_note_path(id: @personal_note), notice: "Note saved."
    else
      render :new, status: :unprocessable_content
    end
  end

  # The read view (docs/design/notes.md, A note).
  def show
  end

  def edit
  end

  # Title, color, collection and body, saved only when the form's base is the note as it is now (the version check).
  # Anything refused shows the form again with the reason. A stale save shows the note as it is now, with what the form
  # sent under "What you wrote".
  def update
    base = params.dig(:personal_note, :base)
    attributes = note_attributes(stale: -> { !@personal_note.reload.based_on?(base) })

    if @personal_note.revise(attributes, base:)
      redirect_to household_personal_note_path(id: @personal_note), notice: "Note saved."
    else
      render :edit, status: :unprocessable_content
    end
  rescue ActiveRecord::StaleObjectError
    @written = PersonalNote.new(attributes.except(:tag_names))
    @written_tag_names = attributes.fetch(:tag_names, [])
    render :edit, status: :conflict
  end

  def destroy
    @personal_note.destroy!
    redirect_to household_personal_notes_path, notice: "Note deleted."
  end

  private

  def set_personal_note
    @personal_note = Current.user.personal_notes.preloaded.find(params[:id])
    authorize @personal_note
  end

  def of_color(notes)
    @color ? notes.colored(@color) : notes
  end

  # A blank collection_id takes the note out of any collection. tag_names, the names the tag editor showed, are added
  # by create, and are only for "What you wrote" on update. A collection that isn't found is a 404, unless the save will be refused as stale (deleted in
  # another window since the form was rendered): then it's left out, so "What you wrote" still shows the rest. stale
  # is asked only then, after the lookup, so it reads the note as it is now: updated_at only moves forward, so a note
  # changed before the lookup stays stale under revise's lock.
  def note_attributes(stale: -> { false })
    attributes = params.expect(personal_note: [ :title, :color, :collection_id, :body, tag_names: [] ]).to_h
    if attributes.key?(:collection_id)
      collection_id = attributes.delete(:collection_id).presence
      collections = Current.user.collections
      attributes[:collection] = collection_id && (collections.find_by(id: collection_id) || (collections.find(collection_id) unless stale.call))
    end
    attributes
  end
end
