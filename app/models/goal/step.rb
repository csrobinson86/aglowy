# One step towards a goal, for everyone or for named people (docs/design/goals.md, Goal::Step).
# No assignments means Everyone. Every write takes the goal's lock and rereads what it depends on
# behind it, so a tick or an assignment can't slip past a reassignment, a deactivation or an archival.
class Goal::Step < ApplicationRecord
  belongs_to :goal
  # Set when the step is scheduled as a family study; the database unlinks it if the study is deleted.
  belongs_to :family_study, optional: true
  has_many :assignments, dependent: :delete_all, inverse_of: :step
  has_many :assignees, through: :assignments, source: :user
  has_many :completions, dependent: :delete_all, inverse_of: :step

  encrypts :title

  validates :title, presence: true
  validate :family_study_in_goal_household, if: :family_study

  def everyone?
    assignments.empty?
  end

  # Everyone (or a personal goal's step): a tick with no person. Named people: every one of them has ticked.
  # Answers from loaded records, so a preloaded goal asks no query per step.
  def done?
    everyone? ? ticked_for?(nil) : assigned_user_ids.all? { ticked_for?(it) }
  end

  # Theirs: every Everyone step, and the named steps naming them.
  def for?(user)
    everyone? || user.id.in?(assigned_user_ids)
  end

  def done_for?(user)
    everyone? ? ticked_for?(nil) : user.id.in?(assigned_user_ids) && ticked_for?(user.id)
  end

  # Whose parts can be ticked: nil for done together on an Everyone step, or each named person's id.
  def parts
    everyone? ? [ nil ] : assigned_user_ids
  end

  # The tick for a part, if it's been made.
  def tick_for(user_id)
    completions.find { it.user_id == user_id }
  end

  # Who it's for: every active member on a family goal's Everyone step, no one on a personal goal's, otherwise the
  # people named. Assignments have no order, so neither do a named step's people.
  def people
    everyone? ? goal.assignable_users : assignments.map(&:user)
  end

  # [ticked, waiting]: its people, split by who has done their part.
  def done_and_waiting
    people.partition { done_for?(it) }
  end

  # When the latest tick was made, or nil with none.
  def completed_at
    completions.map(&:created_at).max
  end

  # Some of a named step's people have ticked, not all.
  def partly_done?
    !everyone? && !done? && completions.any?
  end

  # A tick not made yet, for the policy to judge. It's given this step without joining completions
  # (Association#target= doesn't set the inverse), so done? and the progress counts don't see it.
  def new_tick(user_id)
    Completion.new(user_id: user_id).tap { it.association(:step).target = self }
  end

  # An empty list means Everyone. Assignments that stay are kept; every assignee is rechecked as an active
  # member under the lock, and ticks that no longer fit are deleted (docs/design/goals.md, "Changing who a step is for").
  # Editing a step needs an open goal, so a finished goal's ticks are kept.
  def reassign(to:)
    goal.under_lock do
      goal.require_open!
      assignments.where.not(user: to).delete_all
      to.uniq.each { assignments.find_or_initialize_by(user: it).save! }
      delete_ticks_that_no_longer_fit(to.map(&:id))
    end
  ensure
    assignments.reset
    assignees.reset
    completions.reset
  end

  # Editing a step: its title, due date and people at once. The form's lock_version is checked even when only
  # the people change (touch writes the row), and a stale or invalid edit rolls everything back, ticks included.
  # The title is checked and the people reassigned before the row is written, so a failure leaves this record's
  # lock_version as the database has it, ready for the form to show again.
  def revise(title:, due_on:, assignees:, lock_version:)
    goal.under_lock do
      goal.require_open!
      assign_attributes(title: title, due_on: due_on, lock_version: lock_version)
      validate!
      reassign(to: assignees)
      changed? ? save! : touch
    end
  rescue ActiveRecord::RecordInvalid => error
    errors.add(:assignments, :invalid) if error.record.is_a?(Assignment)
    raise
  end

  # Its people and ticks go with it (dependent: :delete_all, and cascades underneath).
  def remove
    goal.under_lock do
      goal.require_open!
      destroy!
    end
  end

  # A person's part of a named step, or nil for done together. Ticking twice is a no-op. The completion's
  # validations recheck, behind the lock, that the person is still named and still an active member.
  # (`for` is a keyword, so it's read through the binding.)
  def tick(for:, by:)
    user = binding.local_variable_get(:for)

    goal.under_lock do
      goal.require_open!
      assignments.reset
      completions.find_by(user: user) || completions.create!(user: user, completed_by: by)
    end
  ensure
    completions.reset
  end

  # Nothing is checked about the person whose tick goes, so an adult can always remove a departed member's tick.
  # Unticking a done step also lets go of anyone named on it who has left, so it depends only on people
  # still there (docs/design/goals.md, "Unticking a step someone has left"). Removing no tick changes nothing.
  def untick(for:)
    user = binding.local_variable_get(:for)

    goal.under_lock do
      goal.require_open!
      assignments.reset
      completions.reset
      was_done = done?
      unticked = completions.where(user: user).delete_all.positive?
      let_go_of_people_who_left if was_done && unticked
    end
  ensure
    assignments.reset
    assignees.reset
    completions.reset
  end

  private
    # Only a family goal's steps become studies, and only studies of that household.
    def family_study_in_goal_household
      errors.add(:family_study, "must be in the goal's household") unless family_study.household_id == goal.household_id
    end

    def assigned_user_ids
      assignments.map(&:user_id)
    end

    def ticked_for?(user_id)
      completions.any? { it.user_id == user_id }
    end

    # Only a named step can name someone who left, and only a family goal's steps are named.
    def let_go_of_people_who_left
      unless everyone?
        left = assignments.where.not(user_id: goal.household.memberships.active.select(:user_id)).select(:user_id)
        completions.where(user_id: left).delete_all
        assignments.where(user_id: left).delete_all
      end
    end

    def delete_ticks_that_no_longer_fit(user_ids)
      if user_ids.empty?
        completions.where.not(user_id: nil).delete_all
      else
        completions.where(user_id: nil).or(completions.where.not(user_id: user_ids)).delete_all
      end
    end
end
