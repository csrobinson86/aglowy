class FamilyStudies::Sessions::ResourcesController < ApplicationController
  include FamilyStudySessionScoped

  def create
    @resource = @study_session.resources.new(resource_params)

    if @resource.save
      redirect_to_study_session notice: "Link added."
    else
      render "family_studies/sessions/show", status: :unprocessable_content
    end
  end

  # Through the session, so another session's or household's resource is a 404.
  def destroy
    resource = @study_session.resources.find(params[:id]).tap(&:destroy!)
    redirect_to_study_session notice: "#{resource.kind.capitalize} removed."
  end

  private

  def resource_params
    params.expect(family_study_resource: [ :url ])
  end
end
