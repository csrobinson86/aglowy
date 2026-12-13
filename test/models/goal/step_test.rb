require "test_helper"

class Goal::StepTest < ActiveSupport::TestCase
  setup do
    @eli = users(:eli)
    @sofia = users(:sofia)
  end

  test "an everyone step is done after one tick with no person" do
    step = goal_steps(:read_john)
    assert step.everyone?
    assert_not step.done?

    step.tick(for: nil, by: users(:spouse))

    assert step.done?
    assert step.reload.done?
    assert step.done_for?(@eli), "a step done together is done for everyone"
  end

  test "the parables step isn't done with Eli's tick and is done after Sofia's" do
    step = goal_steps(:parables)
    assert_equal [ @eli, @sofia ].sort_by(&:id), step.assignees.sort_by(&:id)
    assert_not step.done?

    step.tick(for: @sofia, by: users(:spouse))

    assert step.done?
    assert step.reload.done?
  end

  test "done_for?(eli) is true on the parables step before Sofia ticks" do
    step = goal_steps(:parables)

    assert step.done_for?(@eli)
    assert_not step.done_for?(@sofia)
    assert_not step.done_for?(users(:spouse)), "a step that doesn't name someone is never done for them"
  end

  test "an assignee who isn't an active member of the household is invalid" do
    assignment = goal_steps(:read_john).assignments.new(user: users(:former))

    assert_not assignment.valid?
    assert_includes assignment.errors[:user], "must be an active member of the household"
    assert_not goal_steps(:read_john).assignments.new(user: users(:outsider)).valid?
    assert goal_steps(:read_john).assignments.new(user: @eli).valid?
  end

  test "a personal goal's steps can't have assignments" do
    step = goals(:spouse_bible_reading).add_step(title: "Read Genesis")

    assignment = step.assignments.new(user: users(:spouse))

    assert_not assignment.valid?
    assert_includes assignment.errors[:base], "A personal goal's steps are for its owner only"
  end

  test "a family study from another household can't be linked" do
    step = goal_steps(:read_luke)
    other = households(:other).schedule_family_study(frequency: :once, starts_on: 3.days.from_now.to_date, time_of_day: "18:00")

    step.family_study = other
    assert_not step.valid?
    assert_includes step.errors[:family_study], "must be in the goal's household"

    step.family_study = family_studies(:weekly)
    assert step.valid?
  end

  test "a personal goal's steps can't be linked to a family study" do
    step = goals(:spouse_bible_reading).add_step(title: "Read Genesis")

    step.family_study = family_studies(:weekly)

    assert_not step.valid?
    assert_includes step.errors[:family_study], "must be in the goal's household"
  end

  test "a completion for someone not named on the step is invalid" do
    completion = goal_steps(:parables).completions.new(user: users(:spouse), completed_by: users(:spouse))

    assert_not completion.valid?
    assert_includes completion.errors[:user], "isn't named on this step"
  end

  test "a completion on a named step needs a person, and one on an everyone step mustn't have one" do
    together = goal_steps(:parables).completions.new(user: nil, completed_by: users(:spouse))
    assert_not together.valid?
    assert_includes together.errors[:user], "isn't named on this step"

    for_eli = goal_steps(:read_john).completions.new(user: @eli, completed_by: users(:spouse))
    assert_not for_eli.valid?
    assert_includes for_eli.errors[:user], "must be blank on a step for everyone"
  end

  test "ticking a step of a completed goal is refused" do
    step = goal_steps(:read_john)
    goals(:gospels).complete(by: users(:spouse))

    assert_raises(ActiveRecord::RecordInvalid) { step.tick(for: nil, by: users(:spouse)) }
    assert_empty step.completions.reload
  end

  test "ticking a step of an archived goal is refused, even from a step loaded before it was archived" do
    step = goal_steps(:read_john)
    assert step.goal.open?
    Goal::Archival.create!(goal: goals(:gospels), archived_by: users(:head))

    assert_raises(ActiveRecord::RecordInvalid) { step.tick(for: nil, by: users(:spouse)) }
  end

  test "ticking twice is a no-op" do
    step = goal_steps(:parables)

    step.tick(for: @eli, by: users(:spouse))

    assert_equal 1, step.completions.where(user: @eli).count
    assert_equal @eli, step.completions.find_by!(user: @eli).completed_by, "the first tick stays"
  end

  test "untick removes only that person's tick" do
    step = goal_steps(:parables)
    step.tick(for: @sofia, by: users(:spouse))

    step.untick(for: @eli)

    assert_not step.done?
    assert_not step.done_for?(@eli)
    assert step.done_for?(@sofia)
  end

  test "untick removes a done-together tick" do
    step = goal_steps(:read_matthew)

    step.untick(for: nil)

    assert_not step.done?
  end

  test "untick removes the tick of someone who has left" do
    step = goal_steps(:parables)
    assert memberships(:eli_in_home).deactivate

    step.untick(for: @eli)

    assert_not step.done_for?(@eli)
  end

  test "unticking a step of a completed goal is refused" do
    step = goal_steps(:read_matthew)
    goals(:gospels).complete(by: users(:spouse))

    assert_raises(ActiveRecord::RecordInvalid) { step.untick(for: nil) }
    assert step.reload.done?
  end

  test "reassigning the done Everyone step \"Read Matthew together\" to Eli deletes the done-together tick" do
    step = goal_steps(:read_matthew)
    assert step.done?

    step.reassign(to: [ @eli ])

    assert_equal [ @eli ], step.assignees
    assert_empty step.completions
    assert_not step.done?
    assert_not step.reload.done?
  end

  test "removing Eli from the parables step deletes his tick and keeps Sofia's assignment" do
    step = goal_steps(:parables)
    eli_tick = goal_step_completions(:parables_eli)

    step.reassign(to: [ @sofia ])

    assert_equal [ @sofia ], step.assignees
    assert goal_step_assignments(:parables_sofia).reload, "Sofia's assignment is the same record"
    assert_not Goal::Step::Completion.exists?(eli_tick.id)
  end

  test "adding someone to a named step leaves the others' ticks alone" do
    step = goal_steps(:parables)

    step.reassign(to: [ @eli, @sofia, users(:spouse) ])

    assert_equal 3, step.assignees.count
    assert step.done_for?(@eli)
  end

  test "reassigning a named step to everyone deletes the per-person ticks" do
    step = goal_steps(:parables)

    step.reassign(to: [])

    assert step.everyone?
    assert_empty step.completions
  end

  test "reassigning an everyone step to everyone keeps its done-together tick" do
    step = goal_steps(:read_matthew)

    step.reassign(to: [])

    assert step.done?
  end

  test "reassigning a step of a completed goal is refused and keeps its ticks" do
    step = goal_steps(:parables)
    goals(:gospels).complete(by: users(:spouse))

    assert_raises(ActiveRecord::RecordInvalid) { step.reassign(to: []) }
    assert_equal [ @eli, @sofia ].sort_by(&:id), step.assignees.sort_by(&:id)
    assert step.done_for?(@eli)
  end

  test "assignees loaded before a reassignment show the new people after it" do
    step = goal_steps(:parables)
    assert_includes step.assignees.load, @eli

    step.reassign(to: [ @sofia ])

    assert_equal [ @sofia ], step.assignees.to_a
  end

  test "reassigning to someone whose membership was just deactivated is refused" do
    step = goal_steps(:read_john)
    assert memberships(:sofia_in_home).deactivate

    assert_raises(ActiveRecord::RecordInvalid) { step.reassign(to: [ @eli, @sofia ]) }
    assert step.reload.everyone?, "nothing is written when one assignee is refused"
  end

  test "ticking for Eli after a reassignment has removed him is refused" do
    step = goal_steps(:parables)
    step.completions.where(user: @eli).delete_all
    assert_includes step.assignees.to_a, @eli

    Goal::Step.find(step.id).reassign(to: [ @sofia ])

    assert_raises(ActiveRecord::RecordInvalid) { step.tick(for: @eli, by: users(:spouse)) }
    assert_not step.completions.reload.exists?(user: @eli)
  end

  test "ticking for someone who has left is refused" do
    step = goal_steps(:parables)
    assert memberships(:sofia_in_home).deactivate

    error = assert_raises(ActiveRecord::RecordInvalid) { step.tick(for: @sofia, by: users(:spouse)) }
    assert_includes error.record.errors[:user], "isn't named on this step"
  end

  # Deactivating takes a leaver off open steps; the completion's own check still stands behind it.
  test "ticking for someone still named on the step who is no longer active is refused" do
    step = goal_steps(:parables)
    memberships(:sofia_in_home).update_column(:active, false)

    error = assert_raises(ActiveRecord::RecordInvalid) { step.tick(for: @sofia, by: users(:spouse)) }
    assert_includes error.record.errors[:user], "isn't an active member of the household"
  end

  test "after Eli leaves, unticking the done map step he was named on removes his assignment and tick, so it becomes an Everyone step again" do
    step = goal_steps(:draw_map)
    assert memberships(:eli_in_home).deactivate
    assert step.reload.done?, "a done step keeps him as history"

    step.untick(for: @eli)

    assert step.everyone?
    assert_empty step.assignments.reload
    assert_empty step.completions.reload
    assert_not step.done?
  end

  test "unticking a done step keeps the people who are still there" do
    step = goal_steps(:parables)
    step.tick(for: @sofia, by: users(:spouse))
    assert memberships(:eli_in_home).deactivate

    step.untick(for: @sofia)

    assert_equal [ @sofia ], step.assignees.to_a
    assert_empty step.completions.reload
  end

  test "unticking someone with no tick on a done step keeps the history of people who left" do
    step = goal_steps(:draw_map)
    assert memberships(:eli_in_home).deactivate

    step.untick(for: @sofia)

    assert_equal [ @eli ], step.assignees.to_a
    assert step.reload.done?
  end

  test "unticking a step that isn't done keeps everyone named on it" do
    step = goal_steps(:parables)
    memberships(:sofia_in_home).update_column(:active, false)

    step.untick(for: @eli)

    assert_equal [ @eli, @sofia ].sort_by(&:id), step.assignees.sort_by(&:id)
  end

  test "a failed deactivation (last head) removes nothing" do
    head = users(:head)
    step = goal_steps(:read_john)
    step.reassign(to: [ head ])
    step.tick(for: head, by: head)
    goal_steps(:parables).reassign(to: [ head, @sofia ])

    assert_no_difference [ "Goal::Step::Assignment.count", "Goal::Step::Completion.count" ] do
      assert_not memberships(:head_in_home).deactivate
    end
    assert_equal [ head ], step.reload.assignees.to_a
  end

  test "add_step puts new steps last, with their assignees" do
    step = goals(:gospels).add_step(title: "Tell the congregation", due_on: Date.new(2027, 3, 31), assignees: [ @eli ])

    assert_equal 8, step.position
    assert_equal step, goals(:gospels).steps.last
    assert_equal [ @eli ], step.reload.assignees
    assert_equal 1, goals(:spouse_bible_reading).add_step(title: "Read Genesis").position
  end

  test "add_step refuses an assignee who isn't an active member, and a goal that isn't open" do
    assert_raises(ActiveRecord::RecordInvalid) { goals(:gospels).add_step(title: "Visit Grandma", assignees: [ users(:former) ]) }
    assert_raises(ActiveRecord::RecordInvalid) { goals(:proverbs).add_step(title: "Read chapter 1") }
    assert_equal 7, goals(:gospels).steps.count
    assert_empty goals(:proverbs).steps
  end

  test "a family goal's step writes lock the household row" do
    step = goal_steps(:read_john)

    assert_queries_match(/FROM "households" WHERE .* FOR UPDATE/) { goals(:gospels).add_step(title: "One more") }
    assert_queries_match(/FROM "households" WHERE .* FOR UPDATE/) { step.reassign(to: [ @eli ]) }
    assert_queries_match(/FROM "households" WHERE .* FOR UPDATE/) { step.tick(for: @eli, by: @eli) }
    assert_queries_match(/FROM "households" WHERE .* FOR UPDATE/) { step.untick(for: @eli) }
  end

  test "a personal goal's step writes lock the goal row" do
    goal = goals(:spouse_bible_reading)

    step = assert_queries_match(/FROM "goals" WHERE .* FOR UPDATE/) { goal.add_step(title: "Read Genesis") }
    assert_queries_match(/FROM "goals" WHERE .* FOR UPDATE/) { step.tick(for: nil, by: users(:spouse)) }
    assert step.done?
    assert_queries_match(/FROM "goals" WHERE .* FOR UPDATE/) { step.untick(for: nil) }
    assert_not step.done?
  end

  test "done? and done_for? work from preloaded records without a query per step" do
    goal = Goal.preloaded.find(goals(:gospels).id)

    done = assert_queries_count(0) { goal.steps.map(&:done?) }
    assert_queries_count(0) { goal.steps.map { it.done_for?(@eli) } }

    assert_equal [ true, true, true, false, false, false, false ], done
  end

  test "people: an Everyone step's are the active members, a personal goal's step's no one, a named step's its assignees" do
    people = goal_steps(:read_luke).people
    assert_equal households(:home).memberships.active.map(&:user).sort_by(&:id), people.sort_by(&:id)
    assert_not_includes people, users(:former)

    assert_empty goals(:spouse_bible_reading).add_step(title: "Read Genesis").people
    assert_equal [ @eli, @sofia ].sort_by(&:id), goal_steps(:parables).people.sort_by(&:id)
  end

  test "done_and_waiting splits the people by who has ticked" do
    assert_equal [ [], [ users(:spouse) ] ], goal_steps(:share_learned).done_and_waiting
    assert_equal [ [ @eli ], [ @sofia ] ], goal_steps(:parables).done_and_waiting
    assert_equal [ [ @eli ], [] ], goal_steps(:draw_map).done_and_waiting
  end

  test "completed_at is when the latest tick was made, and nil with none" do
    step = goal_steps(:parables)
    step.tick(for: @sofia, by: users(:spouse))
    step.completions.find_by(user: @sofia).update_column(:created_at, Time.utc(2027, 2, 2, 19))

    assert_equal Time.utc(2027, 2, 2, 19), step.reload.completed_at
    assert_equal Time.utc(2027, 1, 18, 19), goal_steps(:draw_map).completed_at
    assert_nil goal_steps(:read_luke).completed_at
  end

  test "partly_done? is a named step with some ticks but not all" do
    assert_not goal_steps(:share_learned).partly_done?, "no ticks"
    assert goal_steps(:parables).partly_done?
    assert_not goal_steps(:draw_map).partly_done?, "done"
    assert_not goal_steps(:read_matthew).partly_done?, "an Everyone step, done together with its one tick"
  end

  test "people, done_and_waiting, completed_at and partly_done? work from preloaded records without a query per step" do
    steps = Goal.preloaded.find(goals(:gospels).id).steps

    assert_queries_count(0) { steps.each { [ it.people, it.done_and_waiting, it.completed_at, it.partly_done? ] } }
  end

  test "title is required and encrypted at rest" do
    assert_not goals(:gospels).steps.new(position: 8).valid?

    raw = Goal::Step.connection.select_value(Goal::Step.where(id: goal_steps(:parables).id).select(:title).to_sql)
    assert_not_includes raw, "parables"
    assert_equal "Find three parables and explain one", goal_steps(:parables).title
  end

  test "database: two \"done together\" completions on one step raise RecordNotUnique (NULLS NOT DISTINCT)" do
    assert_raises ActiveRecord::RecordNotUnique do
      Goal::Step::Completion.insert!({ step_id: goal_steps(:read_matthew).id, completed_by_id: users(:head).id })
    end
  end

  test "database: two completions for the same person on one step raise RecordNotUnique" do
    assert_raises ActiveRecord::RecordNotUnique do
      Goal::Step::Completion.insert!({ step_id: goal_steps(:parables).id, user_id: @eli.id, completed_by_id: users(:head).id })
    end
  end

  test "database: the same person assigned twice raises RecordNotUnique" do
    assert_raises ActiveRecord::RecordNotUnique do
      Goal::Step::Assignment.insert!({ step_id: goal_steps(:parables).id, user_id: @eli.id })
    end
  end

  test "database: a step without a title raises NotNullViolation" do
    assert_raises(ActiveRecord::NotNullViolation) { goal_steps(:parables).update_column(:title, nil) }
  end

  test "database: a step without a position raises NotNullViolation" do
    assert_raises(ActiveRecord::NotNullViolation) { goal_steps(:parables).update_column(:position, nil) }
  end

  test "database: a completion without a completed_by raises NotNullViolation" do
    assert_raises(ActiveRecord::NotNullViolation) { goal_step_completions(:parables_eli).update_column(:completed_by_id, nil) }
  end

  test "database: an assignment without a user raises NotNullViolation" do
    assert_raises(ActiveRecord::NotNullViolation) { goal_step_assignments(:parables_eli).update_column(:user_id, nil) }
  end

  test "database: deleting a linked family study leaves the step, unlinked" do
    step = goal_steps(:read_luke)
    step.update_column(:family_study_id, family_studies(:weekly).id)

    family_studies(:weekly).destroy!

    assert_nil step.reload.family_study_id
  end

  test "revise changes the title, due date and people together, and moves lock_version on" do
    step = goal_steps(:read_luke)

    step.revise(title: "Read Luke", due_on: Date.new(2027, 2, 20), assignees: [ @eli ], lock_version: 0)

    step.reload
    assert_equal [ "Read Luke", Date.new(2027, 2, 20), [ @eli ], 1 ], [ step.title, step.due_on, step.assignees.to_a, step.lock_version ]
  end

  test "revise with only new people still moves lock_version on" do
    step = goal_steps(:read_luke)

    step.revise(title: step.title, due_on: step.due_on, assignees: [ @sofia ], lock_version: 0)

    assert_equal 1, step.reload.lock_version
  end

  test "a stale revise raises StaleObjectError and keeps the ticks and the people" do
    step = goal_steps(:parables)
    Goal::Step.find(step.id).touch

    assert_raises(ActiveRecord::StaleObjectError) do
      step.revise(title: "Find one parable", due_on: nil, assignees: [], lock_version: 0)
    end

    step.reload
    assert_equal "Find three parables and explain one", step.title
    assert_equal [ @eli, @sofia ].sort_by(&:id), step.assignees.sort_by(&:id)
    assert_equal [ @eli.id ], step.completions.map(&:user_id)
  end

  test "revise to someone outside the household is invalid on the step's assignments and writes nothing" do
    step = goal_steps(:parables)

    error = assert_raises(ActiveRecord::RecordInvalid) do
      step.revise(title: "Visit Olive", due_on: nil, assignees: [ users(:outsider) ], lock_version: 0)
    end

    assert_includes step.errors[:assignments], "is invalid"
    assert_equal 0, step.lock_version_in_database
    assert_kind_of Goal::Step::Assignment, error.record
    assert_equal "Find three parables and explain one", step.reload.title
    assert_equal 1, step.completions.count
  end

  test "revising or removing a step of a finished goal is refused" do
    goals(:gospels).archive(by: users(:spouse))

    assert_raises(ActiveRecord::RecordInvalid) { goal_steps(:read_luke).revise(title: "x", due_on: nil, assignees: [], lock_version: 0) }
    assert_raises(ActiveRecord::RecordInvalid) { goal_steps(:read_luke).remove }
    assert Goal::Step.exists?(goal_steps(:read_luke).id)
  end

  test "remove deletes the step with its people and ticks" do
    step = goal_steps(:parables)

    step.remove

    assert_not Goal::Step.exists?(step.id)
    assert_not Goal::Step::Assignment.exists?(step_id: step.id)
    assert_not Goal::Step::Completion.exists?(step_id: step.id)
  end
end
