# /invitation?token=… signed in (docs/design/invitations.md, Accepting): Join or Decline (InvitationAcceptance), or a
# warning when the invitation is for another email. Signed out, the router sends the same URL to
# InvitationSignupsController.
class InvitationAcceptancesController < ApplicationController
  include InvitationTokened

  before_action :set_invitation_acceptance
  before_action :require_invited_identity, only: %i[ create destroy ]

  def show
    render @invitation_acceptance.for_identity? ? :confirm : :wrong_email
  end

  def create
    if @invitation_acceptance.join
      redirect_to household_root_path(household_id: @invitation_acceptance.household), notice: "Welcome to the #{@invitation_acceptance.household.name}."
    else
      render_invalid
    end
  end

  def destroy
    if @invitation_acceptance.decline
      redirect_to households_path, notice: "Invitation declined."
    else
      render_invalid
    end
  end

  private

  def set_invitation_acceptance
    @invitation_acceptance = InvitationAcceptance.new(token: params[:token], identity: Current.identity)
    render_invalid unless @invitation_acceptance.invitation
  end

  # Someone signed in with another email can't answer it, and isn't told more than the page already shows.
  def require_invited_identity
    render_invalid unless @invitation_acceptance.for_identity?
  end
end
