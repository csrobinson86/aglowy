require "test_helper"

# Sharing tells the household (docs/design/notifications.md, The kinds: shared_with_you).
class ShareableTest < ActiveSupport::TestCase
  test "sharing notifies every other active member, not the sharer and not an inactive member" do
    note = meeting_notes(:head_midweek)

    note.share_with(households(:home))

    sharing = note.sharings.sole
    notifications = Notification.where(subject: note)
    assert_equal users(:spouse, :child, :eli, :sofia).map(&:id).sort, notifications.map(&:user_id).sort
    assert notifications.all? { it.kind == "shared_with_you" && it.household == households(:home) && it.actor == users(:head) }
    assert notifications.all? { it.dedupe_key == "shared_with_you:#{sharing.id}" }
    assert_not Notification.exists?(user: users(:former))
    assert_not Notification.exists?(user: users(:head))
  end

  test "sharing twice notifies once" do
    note = meeting_notes(:head_midweek)

    note.share_with(households(:home))

    assert_no_difference -> { Notification.count } do
      note.share_with(households(:home))
    end
  end

  test "sharing a personal goal notifies the household too" do
    goal = goals(:spouse_bible_reading)

    goal.share_with(households(:home))

    assert_equal "Sam shared a goal", users(:head).notifications.sole.title
  end

  test "stopping sharing deletes the household's notifications of it, not another household's" do
    note = meeting_notes(:head_midweek)
    note.share_with(households(:home))
    note.share_with(households(:parents))

    note.stop_sharing_with(households(:home))

    assert_not Notification.exists?(subject: note, household: households(:home))
    assert_equal [ users(:grandparent) ], Notification.where(subject: note).map(&:user)
  end

  test "leaving the household deletes the notifications of the person's notes and goals shared there" do
    note, goal = users(:spouse).start_meeting_note(kind: "midweek", week_of: Date.new(2026, 11, 16)), goals(:spouse_bible_reading)
    note.share_with(households(:home))
    goal.share_with(households(:home))
    meeting_notes(:head_midweek).share_with(households(:home))

    memberships(:spouse_in_home).deactivate

    assert_not Notification.exists?(subject: [ note, goal ])
    assert Notification.exists?(subject: meeting_notes(:head_midweek), user: users(:child))
  end

  test "stopping sharing refreshes the counters of the people whose notifications went" do
    note = meeting_notes(:head_midweek)
    note.share_with(households(:home))

    assert_turbo_stream_broadcasts [ users(:spouse), :notifications ], count: 2 do
      note.stop_sharing_with(households(:home))
    end
  end

  test "a share that ends while its notifications are being made leaves none behind" do
    note = meeting_notes(:head_midweek)
    # Another request stops sharing just after the first notification is made, so its delete misses the rest.
    made = 0
    stop_sharing = ->(_) { MeetingNote.find(note.id).stop_sharing_with(households(:home)) if (made += 1) == 1 }

    Notification::DeliveryJob.stub(:perform_later, stop_sharing) { note.share_with(households(:home)) }

    assert_not Notification.exists?(subject: note)
  end

  test "a note deleted while its notifications are being made leaves none behind" do
    note = meeting_notes(:head_midweek)
    destroy = ->(_) { MeetingNote.find_by(id: note.id)&.destroy! }

    Notification::DeliveryJob.stub(:perform_later, destroy) { note.share_with(households(:home)) }

    assert_not Notification.exists?(subject_type: "MeetingNote", subject_id: note.id)
  end

  # Leaving a household ends the person's shares there (User#leave), one call per kind on their records.
  [ MeetingNote, Goal, MeetingPart, DailyBrief ].each do |model|
    test "stop_sharing_all_with on a person's #{model.model_name.human.pluralize.downcase} ends their shares and notifications in that household only" do
      mine, theirs = own(model, users(:head)), own(model, users(:spouse))
      mine.share_with(households(:home))
      mine.share_with(households(:parents))
      theirs.share_with(households(:home))

      users(:head).public_send(model.model_name.plural).stop_sharing_all_with(households(:home))

      assert_equal [ households(:parents) ], mine.reload.shared_households
      assert_equal [ households(:home) ], theirs.reload.shared_households
      # A daily brief tells nobody when it's shared (notifies_when_shared?).
      notified = model != DailyBrief
      assert_equal (notified ? [ households(:parents).id ] : []), Notification.where(subject: mine).distinct.pluck(:household_id)
      assert_equal notified, Notification.exists?(subject: theirs, household: households(:home))
    end
  end

  test "shared_by_others_with leaves out the viewer's own shared records and keeps others'" do
    mine = meeting_notes(:head_midweek)
    theirs = users(:spouse).start_meeting_note(kind: "midweek", week_of: Date.new(2026, 11, 16))
    [ mine, theirs ].each { it.share_with(households(:home)) }

    assert_equal [ theirs ], MeetingNote.shared_by_others_with(households(:home), users(:head)).to_a
    assert_equal [ mine ], MeetingNote.shared_by_others_with(households(:home), users(:spouse)).to_a
  end

  private
    def own(model, user)
      case model.name
      when "MeetingNote" then user.start_meeting_note(kind: "midweek", week_of: Date.new(2026, 11, 23))
      when "Goal" then user.goals.create!(title: "Read the Psalms", target_on: Date.new(2027, 2, 28), set_by: user)
      when "MeetingPart" then { users(:head) => meeting_parts(:head_conversation), users(:spouse) => meeting_parts(:spouse_talk) }.fetch(user)
      when "DailyBrief" then user.daily_briefs.create!(on: Date.new(2026, 11, 17), plan: {})
      end
    end
end
