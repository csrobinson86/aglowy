require "test_helper"

# Fillable (docs/design/meeting-prep.md, The weekly AI job; docs/design/study-guide.md, StudyGuide): a week the AI fills
# in a step at a time, never replacing a saved step, with the pages it used. Each test goes through both weeks that fill
# in: Get ready's PrepWeek, whose fixture has talk and Bible Reading cards, and a StudyGuide, whose fixture has talk and
# weekend overview parts.
class FillableTest < ActiveSupport::TestCase
  WORKBOOK = { url: "https://wol.jw.org/en/wol/meetings/r1/lp-e/2026/46", title: "Life and Ministry Meeting Workbook" }.freeze
  ARTICLE = { url: "https://wol.jw.org/en/wol/d/r1/lp-e/2026645", title: "The Watchtower, study article" }.freeze

  setup do
    @prep_week = prep_weeks(:home_nov_9)
    @guide = study_guides(:head_nov_9)
  end

  test "fill_in saves items only for steps with none, and leaves a saved one as it was" do
    @prep_week.fill_in([ card("talk", about: "Changed."), card("living") ], pages: [], chat: prep_chat)
    @guide.fill_in([ part("talk"), part("living") ], pages: [], chat: guide_chat)

    assert_equal %w[ talk bible_reading living ], @prep_week.reload.cards.map(&:step)
    assert_equal prep_week_cards(:home_nov_9_talk).about, @prep_week.cards.first.about
    assert_equal %w[ talk living weekend_overview ], @guide.reload.parts.map(&:step)
    assert_equal study_guide_parts(:head_nov_9_talk).content, @guide.parts.first.content
  end

  test "with nothing new, fill_in returns nil and doesn't save a new week" do
    prep_week = households(:home).prep_weeks.new(week_of: Date.new(2026, 11, 16))
    guide = users(:head).study_guides.new(week_of: Date.new(2026, 11, 16))

    assert_nil prep_week.fill_in([], pages: [ WORKBOOK ], chat: prep_chat)
    assert_nil guide.fill_in([], pages: [ WORKBOOK ], chat: guide_chat)
    assert prep_week.new_record?
    assert guide.new_record?

    assert_nil @prep_week.fill_in([ card("talk") ], pages: [ WORKBOOK ], chat: prep_chat)
    assert_nil @guide.fill_in([ part("talk") ], pages: [ WORKBOOK ], chat: guide_chat)
    assert_empty @prep_week.reload.sources
    assert_empty @guide.reload.sources
  end

  test "fill_in links only pages not linked yet, numbered after the existing ones" do
    [ @prep_week, @guide ].each { it.sources.create!(position: 1, **WORKBOOK) }

    @prep_week.reload.fill_in([ card("living") ], pages: [ WORKBOOK, ARTICLE ], chat: prep_chat)
    @guide.reload.fill_in([ part("living") ], pages: [ WORKBOOK, ARTICLE ], chat: guide_chat)

    [ @prep_week, @guide ].each do |week|
      assert_equal [ [ 1, WORKBOOK[:url] ], [ 2, ARTICLE[:url] ] ], week.reload.sources.map { [ it.position, it.url ] }
    end
  end

  test "fill_in leaves out a page with no title" do
    untitled = { url: "https://wol.jw.org/en/wol/d/r1/lp-e/1102021120", title: "" }

    @prep_week.fill_in([ card("living") ], pages: [ untitled, ARTICLE ], chat: prep_chat)
    @guide.fill_in([ part("living") ], pages: [ untitled, ARTICLE ], chat: guide_chat)

    [ @prep_week, @guide ].each do |week|
      assert_equal [ [ 1, ARTICLE[:url], ARTICLE[:title] ] ], week.reload.sources.map { [ it.position, it.url, it.title ] }
    end
  end

  test "fill_in records the chat and returns the week" do
    prep_chat, guide_chat = self.prep_chat, self.guide_chat

    assert_equal @prep_week, @prep_week.fill_in([ card("living") ], pages: [], chat: prep_chat)
    assert_equal @guide, @guide.fill_in([ part("living") ], pages: [], chat: guide_chat)
    assert_equal prep_chat, @prep_week.reload.chat
    assert_equal guide_chat, @guide.reload.chat
  end

  private
    # A card's attributes as PrepWeek.cards_from_reply gives them.
    def card(step, **attributes)
      { step:, meeting: PrepWeek::Card::STEPS.fetch(step), about: "Jehovah helps us.", quality: "loving", quality_line: "He loves us.",
        i_can: "Pray.", **attributes }
    end

    # A part's attributes as StudyGuide.parts_from_reply gives them.
    def part(step)
      { step:, content: valid_study_guide_content(step) }
    end

    def prep_chat
      Chat.create!(user: users(:head), household: households(:home), purpose: "meeting_prep")
    end

    # A study guide's chat is the person's, with no household.
    def guide_chat
      Chat.create!(user: users(:head), purpose: "study_guide")
    end
end
