require "test_helper"

# What leaving a household does to the person's own things (docs/design/users.md; Membership#deactivate).
class User::DepartableTest < ActiveSupport::TestCase
  test "leave ends every kind of share there, takes them off open goal steps there and clears go bags for them there, and touches nothing in another household" do
    head = users(:head)
    shared = [ meeting_notes(:head_midweek), head.goals.create!(title: "Read the Psalms", target_on: Date.new(2027, 2, 28), set_by: head),
               meeting_parts(:head_conversation), head.daily_briefs.create!(on: Date.new(2026, 11, 17), plan: {}) ]
    shared.each { it.share_with(households(:home)); it.share_with(households(:parents)) }
    home_step = goal_steps(:read_john).tap { it.reassign(to: [ head ]) }
    parents_step = households(:parents).goals.create!(set_by: head, title: "Visit the sick", target_on: Date.new(2027, 5, 1))
      .add_step(title: "Bake bread", assignees: [ head ])
    home_bag = go_bags(:family).tap { it.update!(for_user: head) }
    parents_bag = households(:parents).go_bags.create!(name: "Car kit", for_user: head, created_by: users(:grandparent))

    head.leave(households(:home))

    shared.each do |record|
      assert_equal [ households(:parents) ], record.reload.shared_households, "#{record.class} is still shared at home"
      assert_not Notification.exists?(subject: record, household: households(:home)), "#{record.class} still notifies at home"
    end
    assert_empty home_step.reload.assignees
    assert_equal [ head ], parents_step.reload.assignees.to_a
    assert_nil home_bag.reload.for_user_id
    assert_equal head, parents_bag.reload.for_user
  end

  # A Shareable model missing from the list would keep its shares after its owner leaves.
  test "every Shareable model is in the list" do
    Rails.application.eager_load!
    shareables = ApplicationRecord.descendants.select { it.include?(Shareable) }
    listed = User::Departable::SHAREABLE_ASSOCIATIONS.map { User.reflect_on_association(it).klass }

    assert_equal shareables.sort_by(&:name), listed.sort_by(&:name)
  end
end
