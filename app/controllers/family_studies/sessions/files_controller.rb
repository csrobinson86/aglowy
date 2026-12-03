# Files the drop zone has uploaded become file resources on the session.
class FamilyStudies::Sessions::FilesController < ApplicationController
  include FamilyStudySessionScoped

  def create
    resources = @study_session.add_files(params.expect(files: []))

    if resources.empty?
      redirect_to_study_session alert: "Those files couldn't be found. Upload them again."
    elsif (refused = resources.find { it.errors.any? })
      redirect_to_study_session alert: refused.errors[:base].first || "#{refused.title} wasn't added: it #{refused.errors[:file].to_sentence}."
    else
      redirect_to_study_session notice: "#{helpers.pluralize(resources.size, "file")} added."
    end
  end
end
