module SharingHelper
  # "Private", or every household that can read it: "Shared with The Grandparent Family and The Head Family", in name
  # order as Shareable#shared_households reads them. Every household, not just this one, so nothing reads "Private"
  # while others can read it (frames life-and-ministry-note.png, share-dialog.png).
  def sharing_label(shareable)
    households = shareable.shared_households
    households.any? ? "Shared with #{households.map(&:name).to_sentence}" : "Private"
  end
end
