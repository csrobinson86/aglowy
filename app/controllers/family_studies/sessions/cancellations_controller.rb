# Cancelling one session, and undoing it. The rest of the series isn't touched (scheduling rule 6).
class FamilyStudies::Sessions::CancellationsController < ApplicationController
  include FamilyStudySessionScoped

  def create
    @study_session.cancel
    redirect_to_study_session notice: "Session cancelled."
  end

  def destroy
    @study_session.restore
    redirect_to_study_session notice: "Session restored."
  end
end
