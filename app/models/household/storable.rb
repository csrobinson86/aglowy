# A household's file storage and its quota (docs/design/family-studies.md, Files).
module Household::Storable
  extend ActiveSupport::Concern

  # The household's files share one quota; links don't count (docs/design/family-studies.md, Files).
  # One SUM over the blobs attached to its file resources, never loading them.
  def storage_used
    stored_blobs.sum(:byte_size)
  end

  # What attaching the blobs would add: one the household already stores counts once, as storage_used counts it.
  def storage_added_by(blobs)
    stored_ids = stored_blobs.where(id: blobs.filter_map(&:id)).pluck(:id)
    blobs.uniq.reject { it.id.in?(stored_ids) }.sum(&:byte_size)
  end

  def storage_quota
    Rails.configuration.x.storage.household_quota
  end

  def storage_nearly_full?
    storage_used >= storage_quota * Rails.configuration.x.storage.warning_ratio
  end

  def storage_full?
    storage_used >= storage_quota
  end

  def fits_in_storage?(byte_size)
    storage_used + byte_size <= storage_quota
  end

  # Rounded down, so the warning never says 100% while there's still room.
  def storage_percent_used
    storage_used * 100 / storage_quota
  end

  def storage_quota_in_words
    ActiveSupport::NumberHelper.number_to_human_size(storage_quota)
  end

  def storage_full_message
    "Your household has used its #{storage_quota_in_words} of file storage. Remove some files to add more."
  end

  private
    def stored_blobs
      attachments = ActiveStorage::Attachment.where(record_type: FamilyStudy::Resource.polymorphic_name, name: "file", record_id: family_study_resources.select(:id))
      ActiveStorage::Blob.where(id: attachments.select(:blob_id))
    end
end
