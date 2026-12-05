# Shared, read-only, with households its owner (the record's user) belongs to, one sharing per household.
# Leaving a household ends the owner's shares there for good: User#leave deletes them (stop_sharing_all_with), and
# shared_with joins the owner's active membership as a second guard, so rejoining never brings an old
# share back (docs/design/meeting-notes.md, "Leaving ends a share for good"; docs/design/goals.md, Goal::Sharing).
module Shareable
  extend ActiveSupport::Concern

  included do
    has_many :sharings, dependent: :delete_all
    has_many :shared_households, -> { order(:name) }, through: :sharings, source: :household

    # Shared there by an owner who is still an active member there. A subquery, not a join on the outer query,
    # so chaining preloaded still preloads (a referenced join would eager load and drop the associations' order).
    scope :shared_with, ->(household) do
      where(id: unscoped.joins(:sharings).where(sharings: { household_id: household }).select(:id))
        .where(user_id: household.memberships.active.select(:user_id))
    end
    # What the others there share with +viewer+: never the viewer's own.
    scope :shared_by_others_with, ->(household, viewer) { shared_with(household).where.not(user: viewer) }
  end

  class_methods do
    # Ends the shares of the relation's records in +household+, and their "shared with you" notifications there, as
    # leaving does (User#leave): user.goals.stop_sharing_all_with(household). Through an association this runs in its
    # scope, so select(:id) is that person's records. A kind that stays quiet when shared has no notifications to find.
    def stop_sharing_all_with(household)
      sharings = reflect_on_association(:sharings)
      sharings.klass.where(household:, sharings.foreign_key => select(:id)).delete_all
      Notification.where(household:, subject_type: polymorphic_name, subject_id: select(:id)).withdraw
    end
  end

  # Takes the household lock Membership#deactivate takes and rechecks the owner's active membership behind it,
  # so a share can't slip in just after the owner leaves. Not a member (or no owner, as on a family goal):
  # RecordNotFound, a 404. The lock also serializes two shares at once, so sharing twice leaves one record.
  # Then, outside the lock, every other active member hears about it, once per sharing: sharing again finds the
  # same sharing, so its dedupe key makes no second notification (docs/design/notifications.md, shared_with_you).
  # A record that stays quiet when shared (notifies_when_shared?) tells nobody.
  def share_with(household)
    sharing = transaction do
      household.lock!
      household.memberships.active.find_by!(user_id: user_id)
      sharings.find_or_create_by!(household: household)
    end
    shared_households.reset
    notify_household_of(household, sharing) if notifies_when_shared?
  end

  # The filtered delete_all leaves loaded sharings alone, so they're reset for the page that answers from this record.
  # Its "shared with you" notifications there go too, so nobody's inbox shows what's private again. A record that stays
  # quiet when shared has none, nor a notifications association to read them from.
  def stop_sharing_with(household)
    sharings.where(household: household).delete_all
    notifications.where(household: household).withdraw if notifies_when_shared?
    sharings.reset
    shared_households.reset
  end

  # Reads the loaded sharings, so a list that includes them asks nothing more.
  def shared_with?(household)
    sharings.any? { it.household_id == household.id }
  end

  # The owner's other active households that won't see it once it's shared with this one, as the share
  # dialog names them. One it's already shared with is left out, so the dialog never says a household that
  # can read it won't.
  def households_not_shared_with_besides(household)
    user.active_households.where.not(id: household).where.not(id: sharings.select(:household_id)).order(:name)
  end

  private
    # True unless the record says otherwise: a daily brief is shared every morning, and a notification each time would
    # nag (docs/design/daily-brief.md, For the children, and sharing).
    def notifies_when_shared? = true

    def notify_household_of(household, sharing)
      household.memberships.active.where.not(user_id: user_id).includes(:user).each do |membership|
        membership.user.notify(kind: "shared_with_you", household:, subject: self, actor: user, dedupe_key: "shared_with_you:#{sharing.id}")
      end
      take_back_notifications_of(sharing) unless sharings.lock.exists?(sharing.id)
    end

    # The share ended, or this was deleted, while they were being made: that request's delete may have run before they
    # existed. Ending deletes the sharing before its notifications (destroying does too: the record includes Shareable
    # before it declares its notifications), and FOR UPDATE above waits for an uncommitted end, so either that delete
    # sees them or this check sees the sharing gone, and none outlive the share.
    def take_back_notifications_of(sharing)
      notifications.where(dedupe_key: "shared_with_you:#{sharing.id}").withdraw
    end
end
