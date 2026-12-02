# What leaving a household does to the person's own things. Membership#deactivate calls leave inside its transaction,
# under the household's lock, so it happens with the seat going and can't race a share or an assignment.
module User::Departable
  extend ActiveSupport::Concern

  # The person's records of each Shareable kind. A list kept by hand, not gathered as models include Shareable: in
  # development a model loads only when it's used, so a gathered list could miss one, and that kind's shares would
  # outlive the membership. A test fails when a Shareable model is missing here.
  SHAREABLE_ASSOCIATIONS = %i[ meeting_notes goals meeting_parts daily_briefs ].freeze

  # Ends their shares there for good, with their "shared with you" notifications, so rejoining never brings them back
  # (docs/design/meeting-notes.md, "Leaving ends a share for good"). Takes them off the steps not yet done in the
  # household's goals (docs/design/goals.md, "Leaving a household"), and makes the household's go bags that were for
  # them for everyone (docs/design/go-bags.md, GoBag).
  def leave(household)
    SHAREABLE_ASSOCIATIONS.each { public_send(it).stop_sharing_all_with(household) }
    leave_open_goal_steps_in(household)
    stop_being_go_bag_owner_in(household)
  end

  private
    # So a step naming only someone who left can still be finished. Done steps keep their assignments and ticks as
    # history. A person's tick on a named step always has an assignment beside it.
    def leave_open_goal_steps_in(household)
      named_steps = household.goal_steps.where(id: Goal::Step::Assignment.where(user: self).select(:step_id))
      open_steps = named_steps.includes(:assignments, :completions).reject(&:done?)

      Goal::Step::Completion.where(user: self, step: open_steps).delete_all
      Goal::Step::Assignment.where(user: self, step: open_steps).delete_all
    end

    # They then read "For everyone".
    def stop_being_go_bag_owner_in(household)
      household.go_bags.where(for_user: self).update_all(for_user_id: nil, updated_at: Time.current)
    end
end
