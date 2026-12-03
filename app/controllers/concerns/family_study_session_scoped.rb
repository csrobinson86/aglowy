# The pages under a family study session: its cancellation, files, notes and resources. The session is found through its
# study, so a session id paired with another study's id is a 404. Everything under a session edits it
# (docs/design/family-studies.md, Who can do what).
module FamilyStudySessionScoped
  extend ActiveSupport::Concern

  included do
    include HouseholdScoped

    before_action :set_study_session
  end

  private

  def set_study_session
    @family_study = Current.household.family_studies.find(params[:family_study_id])
    @study_session = @family_study.sessions.find(params[:session_id])
    authorize @study_session, :update?
  end

  def redirect_to_study_session(**flash)
    redirect_to household_family_study_session_path(family_study_id: @family_study, id: @study_session), **flash
  end
end
