require "application_system_test_case"

# Prepare with AI beside a part's preparation (docs/design/meeting-parts.md, Prepare with AI). The test queue adapter
# only enqueues the draft's job; run_ai_job runs it here, answering the provider's request from a saved reply.
class MeetingPartAiTest < ApplicationSystemTestCase
  EDITOR = "lexxy-editor[name='meeting_part[preparation]']"
  END_OF_TEXT = RUBY_PLATFORM.include?("darwin") ? [ :command, :down ] : [ :control, :end ]
  REQUEST = "The person is busy and has a young family."
  OUTLINE = { "aim" => "Leave the person curious.", "opening" => "Say hello.",
              "points" => [ { "heading" => "A promise worth hearing", "scripture" => "Psalm 37:10, 11", "explain" => "It speaks of peace." } ] }.freeze

  setup do
    @part = meeting_parts(:head_conversation)
  end

  # Back to the suite's desktop window after a phone test (use_phone).
  teardown do
    cdp("Emulation.clearDeviceMetricsOverride")
    cdp("Emulation.setTouchEmulationEnabled", enabled: false)
  end

  test "accept the terms, draft an outline, Use this outline, see it in the editor with the Label, and save" do
    sign_in identities(:head)
    visit household_meeting_part_url(household_id: households(:home), id: @part)

    within("turbo-frame#ai_panel") do
      assert_selector "h2", text: "Before you use AI"
      check "I understand how AI drafts work"
      click_on "Turn on AI drafts"
      assert_text "15 of 15 left today"
      choose "Sample wording"
      assert_button "Draft wording"
      choose "An outline"
      assert_button "Draft outline"
      fill_in "Anything it should know? (optional)", with: REQUEST
    end
    assert_accessible
    capture_screens("part-ai-start", viewports: ScreenshotHelper::VIEWPORTS.slice(:desktop))

    within("turbo-frame#ai_panel") do
      click_on "Draft outline"
      assert_selector "h2", text: "Drafting with AI"
    end
    assert_selector "turbo-cable-stream-source[data-ai-panel-target='stream'][connected]", visible: :all
    assert_equal REQUEST, @part.drafts.sole.request

    run_ai_job("meeting_part_outline", midway: lambda {
      within("turbo-frame#ai_panel") do
        assert_selector "li", text: "Searching jw.org and wol.jw.org…"
        assert_no_text "Leave the person curious"
      end
    })

    within("turbo-frame#ai_panel") do
      assert_selector "h3", text: "Outline"
      assert_text "Leave the person curious about what the Bible promises for the earth."
      assert_link "Psalm 37:10, 11"
      assert_link "Love People brochure: lesson 1", href: "https://wol.jw.org/en/wol/d/r1/lp-e/1102023301"
      assert_text "14 of 15 left today"
    end
    assert_accessible
    capture_screens("part-ai-outline", viewports: ScreenshotHelper::VIEWPORTS.slice(:desktop))

    click_on "Use this outline"

    assert_selector EDITOR, text: "A promise worth hearing"
    assert_selector ".Label", text: "From an AI draft"
    assert_selector "turbo-frame#ai_panel h2", text: "Outline added"
    assert_accessible

    click_on "Save"

    assert_text "Part saved."
    assert_selector "#{EDITOR} .scripture-link", text: "Psalm 37:10, 11"
    assert_includes @part.reload.preparation.to_plain_text, "A promise worth hearing"
    assert_no_selector ".Label", text: "From an AI draft"
  end

  test "editing the preparation after Use this outline takes the Label away" do
    users(:head).accept_ai_terms(understood: "1")
    meeting_part_draft(@part, status: "drafted", result: { "aim" => "Leave the person curious.", "opening" => "Say hello.",
                                                           "points" => [ { "heading" => "A promise worth hearing", "explain" => "It speaks of peace." } ] })
    sign_in identities(:head)
    visit household_meeting_part_url(household_id: households(:home), id: @part)

    click_on "Use this outline"
    assert_selector ".Label", text: "From an AI draft"

    editable = find("#{EDITOR} [contenteditable='true']")
    editable.click
    editable.send_keys(END_OF_TEXT, " My own words.")

    assert_no_selector ".Label", text: "From an AI draft"
  end

  test "Use this outline goes after the preparation there, saved or not, and saves nothing" do
    users(:head).accept_ai_terms(understood: "1")
    @part.update!(preparation: "<p>My saved words.</p>")
    meeting_part_draft(@part, status: "drafted", result: { "aim" => "Leave the person curious.", "opening" => "Say hello.",
                                                           "points" => [ { "heading" => "A promise worth hearing", "explain" => "It speaks of peace." } ] })
    sign_in identities(:head)
    visit household_meeting_part_url(household_id: households(:home), id: @part)

    editable = find("#{EDITOR} [contenteditable='true']")
    editable.click
    editable.send_keys(END_OF_TEXT, " My unsaved words.")
    click_on "Use this outline"

    assert_selector EDITOR, text: "A promise worth hearing"
    assert_selector EDITOR, text: "My saved words. My unsaved words."
    assert_equal "My saved words.", @part.reload.preparation.to_plain_text.strip
  end

  test "on a phone Prepare with AI opens the panel full-screen, and Use this outline closes it" do
    users(:head).accept_ai_terms(understood: "1")
    use_phone
    sign_in identities(:head)
    visit household_meeting_part_url(household_id: households(:home), id: @part)

    assert_no_selector "dialog[open]"
    click_on "Prepare with AI"
    wait_for_dialog
    within("dialog[open]") do
      assert_field "Anything it should know? (optional)"
      fill_in "Anything it should know? (optional)", with: REQUEST
    end
    assert_accessible
    capture_screens("part-ai-start", viewports: ScreenshotHelper::VIEWPORTS.slice(:phone))
    use_phone # capture_screens leaves the desktop window, which puts the panel back beside the preparation

    within("dialog[open]") do
      click_on "Draft outline"
      assert_selector "h2", text: "Drafting with AI"
    end
    assert_selector "turbo-cable-stream-source[data-ai-panel-target='stream'][connected]", visible: :all
    run_ai_job("meeting_part_outline")

    within("dialog[open]") { assert_selector "h3", text: "Outline" }
    assert_accessible
    capture_screens("part-ai-outline", viewports: ScreenshotHelper::VIEWPORTS.slice(:phone))
    use_phone # capture_screens leaves the desktop window, which puts the panel back beside the preparation

    within("dialog[open]") { click_on "Use this outline" }

    assert_no_selector "dialog[open]"
    assert_selector EDITOR, text: "A promise worth hearing"
    assert_selector ".Label", text: "From an AI draft"
  end

  test "from an outline, write sample wording, ask for a change with a chip, see version 2, Use this wording, and save" do
    users(:head).accept_ai_terms(understood: "1")
    meeting_part_draft(@part, status: "drafted", result: OUTLINE)
    sign_in identities(:head)
    visit household_meeting_part_url(household_id: households(:home), id: @part)

    within("turbo-frame#ai_panel") do
      click_on "Write sample wording"
      assert_selector "h2", text: "Drafting with AI"
    end
    assert_selector "turbo-cable-stream-source[data-ai-panel-target='stream'][connected]", visible: :all
    run_ai_job("meeting_part_wording", midway: lambda {
      within("turbo-frame#ai_panel") do
        assert_selector "li", text: "Searching jw.org and wol.jw.org…"
        assert_no_text "Householder"
      end
    })

    within("turbo-frame#ai_panel") do
      assert_selector "h3", text: "Sample conversation"
      assert_text "Householder"
      assert_text "plus 1 scripture to read"
      assert_link "Psalm 37:10, 11"
      assert_text "Version 1 of the wording"
      assert_link "Back to the outline"
      assert_no_text "Peace on the earth would be nice."
      find("summary", text: "Show all 8 lines").click
      assert_text "Peace on the earth would be nice."
    end
    assert_accessible
    capture_screens("part-ai-wording", viewports: ScreenshotHelper::VIEWPORTS.slice(:desktop))

    within("turbo-frame#ai_panel") do
      click_on "Shorter opening"
      assert_field "Your change", with: "Shorter opening"
      click_on "Change it"
      assert_selector "h2", text: "Drafting with AI"
    end
    assert_selector "turbo-cable-stream-source[data-ai-panel-target='stream'][connected]", visible: :all
    change = MeetingPart::Draft.drafting.sole
    assert_equal [ "wording", "Shorter opening" ], [ change.kind, change.request ]
    run_ai_job("meeting_part_wording")

    within("turbo-frame#ai_panel") do
      assert_text "Version 2 · See version 1"
      assert_text "12 of 15 left today"
    end
    assert_accessible
    capture_screens("part-ai-change", scroll_to: "turbo-frame#ai_panel section", viewports: ScreenshotHelper::VIEWPORTS.slice(:desktop))

    click_on "Use this wording"

    assert_selector EDITOR, text: "Householder: Yes, it's been a hard year"
    assert_selector ".Label", text: "From an AI draft"
    assert_selector "turbo-frame#ai_panel h2", text: "Wording added"
    assert_accessible

    click_on "Save"

    assert_text "Part saved."
    assert_selector "#{EDITOR} .scripture-link", text: "Psalm 37:10, 11"
    assert_includes @part.reload.preparation.to_plain_text, "Many feel that way."
  end

  test "on a phone: sample wording and a change in the full-screen panel" do
    users(:head).accept_ai_terms(understood: "1")
    outline = meeting_part_draft(@part, status: "drafted", result: OUTLINE)
    use_phone
    sign_in identities(:head)
    visit household_meeting_part_url(household_id: households(:home), id: @part)

    click_on "Prepare with AI"
    wait_for_dialog
    within("dialog[open]") do
      click_on "Write sample wording"
      assert_selector "h2", text: "Drafting with AI"
    end
    assert_selector "turbo-cable-stream-source[data-ai-panel-target='stream'][connected]", visible: :all
    run_ai_job("meeting_part_wording")

    within("dialog[open]") { assert_selector "h3", text: "Sample conversation" }
    assert_equal outline, MeetingPart::Draft.wording.sole.revises
    assert_accessible
    capture_screens("part-ai-wording", viewports: ScreenshotHelper::VIEWPORTS.slice(:phone))
    use_phone # capture_screens leaves the desktop window, which puts the panel back beside the preparation

    within("dialog[open]") do
      click_on "Simpler words"
      click_on "Change it"
      assert_selector "h2", text: "Drafting with AI"
    end
    assert_selector "turbo-cable-stream-source[data-ai-panel-target='stream'][connected]", visible: :all
    run_ai_job("meeting_part_wording")

    within("dialog[open]") { assert_text "Version 2 · See version 1" }
    assert_accessible
    capture_screens("part-ai-change", scroll_to: "turbo-frame#ai_panel section", viewports: ScreenshotHelper::VIEWPORTS.slice(:phone))
  end

  test "a child sees no Prepare with AI" do
    sign_in identities(:eli)
    visit household_meeting_part_url(household_id: households(:home), id: meeting_parts(:eli_conversation))

    assert_selector "h1", text: "Starting a Conversation"
    assert_no_selector "turbo-frame#ai_panel"
    assert_no_text "Prepare with AI"
  end

  private
    # The phone frame's size (390 × 844), with touch, so Primer's 44px touch targets apply.
    def use_phone
      emulate_viewport(*ScreenshotHelper::VIEWPORTS[:phone], phone: true)
      emulate_touch(true)
    end
end
