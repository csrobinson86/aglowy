require "test_helper"

# The brief's sections (docs/design/daily-brief.md, The brief; frames brief-today.png and brief-base.png), in the brief's
# order, from its newest written writing and its own copy of the plan. Tuesday 17 November 2026, Hannah's brief from the
# husband-and-father starter.
class DailyBriefs::BriefComponentTest < ViewComponent::TestCase
  include ActiveSupport::Testing::TimeHelpers

  IDS = %w[ daily-brief-daily-text daily-brief-reading daily-brief-quality daily-brief-appreciation daily-brief-focus daily-brief-faith ].freeze

  setup do
    @user = users(:head)
    @user.update!(time_zone: "Central Time (US & Canada)")
    travel_to Time.utc(2026, 11, 17, 15)
    @plan = travel_to(3.days.ago) { DailyBrief::Plan.start(@user, starter: "husband_and_father") }
  end

  test "a written brief draws its six sections in order, with quality and appreciation in the pair" do
    brief = @plan.prepare_brief
    writing = saved_writing(brief)

    render_inline DailyBriefs::BriefComponent.new(brief:, writing:)

    assert_equal IDS, page.all(".daily-brief section.daily-brief-section").map { it[:id] }
    assert_equal %w[ daily-brief-quality daily-brief-appreciation ], page.all(".daily-brief__pair > section").map { it[:id] }
    assert_selector "#daily-brief-reading h2", text: "Matthew 16:21-23"
    assert_selector "#daily-brief-quality h2", text: "Patience"
    assert_selector "#daily-brief-faith h2", text: "Abraham and Moses"
  end

  test "with no writing, the parts from the plan" do
    brief = @plan.prepare_brief

    render_inline DailyBriefs::BriefComponent.new(brief:)

    assert_equal IDS, page.all("section.daily-brief-section").map { it[:id] }
    assert_selector "#daily-brief-daily-text h2", text: "Tuesday, November 17"
    assert_selector "#daily-brief-reading dt", text: "From your week"
    assert_selector "#daily-brief-quality h2", text: "Patience, Mildness"
    assert_selector "#daily-brief-faith h2", text: "Abraham, Moses"
  end

  test "a section that's off isn't drawn, and sections is what's drawn" do
    @plan.update!(sections: DailyBrief::Plan::SECTIONS - [ "reading" ])
    @plan.focus_areas.appreciation.delete_all
    brief = @plan.prepare_brief
    component = DailyBriefs::BriefComponent.new(brief:, writing: saved_writing(brief))

    render_inline component

    drawn = IDS - %w[ daily-brief-reading daily-brief-appreciation ]
    assert_equal drawn, page.all("section.daily-brief-section").map { it[:id] }
    assert_equal drawn, component.sections.map(&:id)
    assert_equal %w[ daily-brief-quality ], page.all(".daily-brief__pair > section").map { it[:id] }
  end

  test "with no quality or appreciation, there's no pair" do
    @plan.focus_areas.where(kind: %w[ quality appreciation ]).delete_all

    render_inline DailyBriefs::BriefComponent.new(brief: @plan.prepare_brief)

    assert_no_selector ".daily-brief__pair"
    assert_selector "#daily-brief-focus"
  end

  test "the reading's look-fors name one verse or several, and say look for when the reference names none" do
    look_for = [ "Matthew 16:22", "Matthew 16:21-23", "Psalm 37:8, 9", "Matthew 16", "not a reference" ].map { { "verses" => it, "text" => "Look." } }
    writing = DailyBrief::Writing.new(result: { "reading" => { "passage" => "Matthew 16:21-23", "look_for" => look_for } })

    render_inline DailyBriefs::BriefComponent.new(brief: @plan.prepare_brief, writing:)

    assert_equal [ "Verse 22", "Verses 21-23", "Verses 8, 9", "Look for", "Look for" ], page.all("#daily-brief-reading dt").map(&:text)
  end

  test "the focus section adds a linked goal's next step beside its focus area, read from the goal, or the goal alone" do
    brief = @plan.prepare_brief
    goal = @user.goals.create!(set_by: @user, title: "Qualify as a ministerial servant", target_on: Date.new(2027, 6, 30))
    @plan.focus_areas.find_by!(position: 2).update!(goal:)
    step = goal.add_step(title: "Ask an elder where I can help")

    rows = ->(written = nil) { focus_rows(DailyBrief.find(brief.id), written).to_h { [ it.label, it.note ] } }

    assert_equal({ "As a husband" => nil, "As a father" => nil,
                   "Reaching out" => "Your goal: Qualify as a ministerial servant · next step: Ask an elder where I can help" }, rows.call)
    assert_equal "Your goal: Qualify as a ministerial servant · next step: Ask an elder where I can help",
                 rows.call([ {}, {}, { "action" => "Finish one thing I said I would do." } ])["Reaching out"], "beside the AI's action too"

    step.tick(for: nil, by: @user)
    assert_equal "Your goal: Qualify as a ministerial servant", rows.call["Reaching out"], "every step done"
  end

  test "the quality and appreciation sections add a linked goal under their last row, the AI's or the plan's" do
    goal = @user.goals.create!(set_by: @user, title: "Be more patient", target_on: Date.new(2027, 6, 30))
    @plan.focus_areas.where(kind: %w[ quality appreciation ]).find_each { it.update!(goal:) }
    brief = DailyBrief.find(@plan.prepare_brief.id)
    written = DailyBrief::Writing.new(result: { "quality" => { "what" => "Waiting", "jesus" => "He waited", "today" => "Wait" },
                                                "appreciation" => { "seen" => "His care", "think" => "Where?" } })

    notes = ->(writing, id) { section(brief, writing, id).rows.to_h { [ it.label, it.note ] }.compact }

    assert_equal({ "From your week" => "Your goal: Be more patient" }, notes.(nil, "daily-brief-quality"))
    assert_equal({ "One way today" => "Your goal: Be more patient" }, notes.(written, "daily-brief-quality"))
    assert_equal({ "Think about" => "Your goal: Be more patient" }, notes.(nil, "daily-brief-appreciation"))
    assert_equal({ "Think about" => "Your goal: Be more patient" }, notes.(written, "daily-brief-appreciation"))
  end

  private
    # The saved reply's fields (test/fixtures/files/ai/daily_brief.json), as the checks keep them.
    def saved_writing(brief)
      body = JSON.parse(file_fixture("ai/daily_brief.json").read)
      daily_brief_writing(brief, status: "written", result: JSON.parse(body["content"].filter_map { it["text"] }.join))
    end

    def section(brief, writing, id)
      DailyBriefs::BriefComponent.new(brief:, writing:).sections.find { it.id == id }
    end

    def focus_rows(brief, focus)
      section(brief, (DailyBrief::Writing.new(result: { "focus" => focus }) if focus), "daily-brief-focus").rows
    end
end
