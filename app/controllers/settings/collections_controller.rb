# Settings → Tags and collections: a collection's Edit and Delete Dialogs, which return here (docs/design/settings.md,
# Tags and collections). Found through Current.user, so another person's is a 404.
class Settings::CollectionsController < ApplicationController
  include HouseholdScoped

  before_action :set_collection

  # Taking it out of a section while things are in it there is refused, in the Dialog, which stays open with the reason.
  def update
    if @collection.revise(collection_params)
      redirect_to household_settings_tags_path, notice: "Collection saved."
    else
      render turbo_stream: turbo_stream.replace(helpers.dom_id(@collection, :edit), partial: "settings/tags/collection_form", locals: { collection: @collection }),
             status: :unprocessable_content
    end
  end

  # The database keeps its studies and notes, out of any collection (on_delete: :nullify).
  def destroy
    @collection.destroy!
    redirect_to household_settings_tags_path, notice: "Deleted #{@collection.name}. Everything in it is kept."
  end

  private

  def set_collection
    @collection = Current.user.collections.find(params[:id])
    authorize @collection
  end

  def collection_params
    params.expect(collection: %i[ name used_in ])
  end
end
