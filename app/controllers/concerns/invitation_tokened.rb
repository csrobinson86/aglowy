# A page at /invitation?token=… (docs/design/invitations.md, Accepting). The token is the permission: there's no
# membership to authorize against yet, so like SignupsController it skips Pundit.
module InvitationTokened
  extend ActiveSupport::Concern

  included do
    layout "focused"
    skip_after_action :verify_authorized
  end

  private

  # Says nothing about why, or which household (docs/design/invitations.md, Traps).
  def render_invalid
    render "invitation_acceptances/invalid", status: :not_found
  end
end
