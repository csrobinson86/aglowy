# The owner's tags on their bookmark, from its Edit dialog (docs/design/bookmarks.md, Pages and routes).
class Bookmarks::TaggingsController < ApplicationController
  include HouseholdScoped
  include TaggableScoped

  private

  # Through Current.user, so someone else's bookmark is a 404.
  def set_taggable
    @taggable = Current.user.bookmarks.find(params[:bookmark_id])
    authorize @taggable, :tag?
  end
end
