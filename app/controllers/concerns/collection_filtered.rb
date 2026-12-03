# A list that takes ?collection= and ?q= (docs/design/personal-study.md, Collection). A collection that isn't on the
# page's list, another person's or one for the other section, narrows it to nothing, like an unknown tag. A collection
# id from a form is found through Current.user.collections, so another person's is a 404.
module CollectionFiltered
  extend ActiveSupport::Concern

  included do
    before_action :set_collection_filter, only: :index
  end

  private

  def set_collection_filter
    @query = params[:q].to_s.squish.presence
    @collection_id = params[:collection].presence
  end

  # From the collections the page already loaded, so no extra query.
  def in_collection(relation, collections)
    return relation unless @collection_id

    @collection = collections.find { it.id == @collection_id }
    relation.in_collection(@collection)
  end

  def searched(relation)
    @query ? relation.matching(@query) : relation
  end

  # A blank collection_id takes it out of any collection.
  def collection_from(attributes)
    return attributes unless attributes.key?(:collection_id)

    collection_id = attributes.delete(:collection_id)
    attributes.merge(collection: collection_id.presence && Current.user.collections.find(collection_id))
  end
end
