# A person's own studies. They're the same in every household the person belongs to, so they're reached through
# Current.user, never Current.household or an id alone (docs/design/personal-study.md, Pages and routes).
# A collection id from the form is looked up through Current.user.collections, so another person's is a 404.
class PersonalStudiesController < ApplicationController
  include HouseholdScoped
  include TagFiltered
  include CollectionFiltered

  before_action :set_personal_study, only: %i[ show update destroy ]

  PAGE_SIZE = 50

  # ?collection= and ?tag= narrow the list, and ?q= searches titles, collection names and tag names. A collection
  # that isn't one of the person's for studies, like an unknown tag, filters the list to nothing. 50 a page, newest first
  # (docs/design/personal-study.md, Pages and routes).
  def index
    authorize PersonalStudy
    @collections = Current.user.collections.for_studies.with_personal_studies_count.positioned
    @tags = Current.user.tags.with_taggings_count.order(:name)
    @filters = { collection: @collection_id, tag: @tag_name, q: @query }.compact
    @total_count = Current.user.personal_studies.count
    studies = tagged(searched(in_collection(Current.user.personal_studies, @collections))).preloaded.recent_first
    @page = Page.new(studies, number: params[:page], size: PAGE_SIZE)
    # Deleting the last study on a later page leaves a page that's now empty: show the last one with studies.
    redirect_to household_personal_studies_path(**@filters, page: (@page.last_number if @page.last_number > 1)) if @page.past_the_end?
  end

  def new
    @personal_study = Current.user.personal_studies.new(collection: Current.user.collections.for_studies.find_by(id: params[:collection]))
    authorize @personal_study
  end

  def create
    @personal_study = Current.user.personal_studies.new(study_attributes(:title, :collection_id))
    @first_question = params.fetch(:personal_study, {}).permit(:prompt)[:prompt]
    authorize @personal_study

    if @personal_study.save
      ask_first_question
      redirect_to household_personal_study_path(id: @personal_study), notice: "Study started."
    else
      render :new, status: :unprocessable_content
    end
  end

  def show
  end

  # Rename and move come here; anything refused shows the page again with the reason.
  def update
    if @personal_study.update(study_attributes(:title, :collection_id))
      redirect_to household_personal_study_path(id: @personal_study), notice: "Study saved."
    else
      render :show, status: :unprocessable_content
    end
  end

  # Under the study's lock, taken before the note's as Save to note takes them, so the two can't deadlock.
  def destroy
    @personal_study.with_lock { @personal_study.destroy! }
    redirect_to household_personal_studies_path, notice: "Study deleted."
  end

  private

  # With whether each answer is in the study's note, for its card's Save to note when the page is shown.
  def set_personal_study
    @personal_study = Current.user.personal_studies.preloaded.includes(questions: :note_saving).find(params[:id])
    authorize @personal_study
  end

  # A first question from the New study page is asked straight away (docs/design/personal-study.md, Pages and routes:
  # New study). One refused (the day's limit, say) leaves the study started, with the reason.
  def ask_first_question
    return if @first_question.blank?

    question = @personal_study.ask(@first_question, by: Current.user, young_reader: Current.membership.child?)
    flash[:alert] = question.errors.full_messages.to_sentence unless question.persisted?
  end

  def study_attributes(*permitted)
    collection_from(params.expect(personal_study: permitted).to_h)
  end
end
