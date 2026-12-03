class FamilyStudies::Sessions::NotesController < ApplicationController
  include FamilyStudySessionScoped

  def edit
  end

  # References typed by hand are linked. Notes with anything but scripture links show the form again with the message.
  def update
    @study_session.assign_attributes(notes_params)
    @study_session.link_scriptures

    if @study_session.save
      redirect_to_study_session notice: "Notes saved."
    else
      render :edit, status: :unprocessable_content
    end
  end

  private

  def notes_params
    params.expect(family_study_session: [ :notes ])
  end
end
