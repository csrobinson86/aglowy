require "test_helper"

# A part's card in the study guide (docs/design/study-guide.md, A part's card). Everything on it is the AI's, so it must
# stay escaped (Trap 5).
class StudyGuides::PartComponentTest < ViewComponent::TestCase
  test "the kicker gives the step and its set length, the Bible Reading's passage, or only the step" do
    { "talk" => "Treasures From God's Word · 10 min.", "congregation_bible_study" => "Congregation Bible Study · 30 min.",
      "watchtower_study" => "Watchtower Study · 60 min.", "bible_reading" => "Bible Reading · Lamentations 1–2",
      "field_ministry" => "Apply Yourself to the Field Ministry" }.each do |step, kicker|
      render_part(step)

      assert_equal kicker, page.find(".study-guide-part__kicker").text.strip, step
    end
  end

  test "the title is the part's own, or the step's fallback" do
    render_part("talk", "title" => "Learn from Jerusalem's fall")
    assert_selector "h2", exact_text: "Learn from Jerusalem's fall"

    { "spiritual_gems" => "Ideas for comments", "bible_reading" => "The Bible reading", "living" => "Living as Christians" }.each do |step, title|
      render_part(step)

      assert_selector "h2", exact_text: title
    end
  end

  test "the rows are each step's lists with a point, labelled in the card's order" do
    point = [ { "text" => "A point." } ]
    note = [ { "paragraphs" => "1–3", "text" => "A note." } ]
    comment = [ { "paragraph" => "2", "text" => "An idea." } ]
    {
      "talk" => [ { "jehovah" => point, "points" => point }, [ "Main points", "About Jehovah" ] ],
      "spiritual_gems" => [ {}, [ "Comment ideas" ] ],
      "bible_reading" => [ { "happens" => point, "teaches" => point, "apply" => point },
                           [ "What happens", "What it teaches about Jehovah", "How we can apply it" ] ],
      "congregation_bible_study" => [ { "notes" => note, "jehovah" => point, "comments" => comment }, [ "Notes", "About Jehovah", "Comment ideas" ] ],
      "watchtower_study" => [ { "notes" => point, "jehovah" => point, "comments" => point }, [ "Notes", "About Jehovah", "Comment ideas" ] ],
      "field_ministry" => [ { "apply" => point }, [ "How we can apply it" ] ],
      "living" => [ { "apply" => point }, [ "How we can apply it" ] ]
    }.each do |step, (lists, labels)|
      render_part(step, **lists)

      assert_equal labels, page.all("dt").map(&:text), step
    end
  end

  test "a list with no points is left out, and a part with no points has no rows" do
    render_part("talk", "points" => [ { "text" => "A point." } ], "jehovah" => [])
    assert_equal [ "Main points" ], page.all("dt").map(&:text)

    render_part("talk")
    assert_no_selector "dl"
  end

  test "a study's note starts with its paragraphs, and a comment idea with its paragraph" do
    render_part("congregation_bible_study", "notes" => [ { "paragraphs" => "4–7", "text" => "A note." } ],
                                            "comments" => [ { "paragraph" => "5", "text" => "An idea." } ])

    assert_selector "li", exact_text: "¶4–7: A note.", normalize_ws: true
    assert_selector "li", exact_text: "¶5: An idea.", normalize_ws: true
  end

  test "a point's ref that parses is a scripture link, and one that doesn't shows none" do
    render_part("talk", "points" => [ { "text" => "He leads.", "ref" => "Psalm 23" }, { "text" => "No such book.", "ref" => "Hezekiah 1" } ])

    page.find("li", text: "He leads.").assert_selector "a.scripture-link", exact_text: "Psalm 23", normalize_ws: true
    page.find("li", text: "No such book.").assert_no_selector "a"
  end

  test "the content goes inside the card, and the card is named by its heading" do
    render_inline(StudyGuides::PartComponent.new(part: part("talk"))) { "Her Get ready card" }

    assert_selector "section.study-guide-part[aria-labelledby='study-guide-talk-heading']", text: "Her Get ready card"
    assert_selector "section h2#study-guide-talk-heading"
  end

  test "the AI's markup is shown as text" do
    render_part("talk", "title" => "<b>Title</b>", "summary" => "<b>Summary</b>", "points" => [ { "text" => "<b>Point</b>" } ])

    assert_selector "h2", exact_text: "<b>Title</b>"
    assert_text "<b>Summary</b>"
    assert_selector "li", exact_text: "<b>Point</b>", normalize_ws: true
    assert_no_selector "b"
  end

  private
    def part(step, **content)
      StudyGuide::Part.new(step:, content: valid_study_guide_content(step).merge(content))
    end

    def render_part(step, **content)
      render_inline(StudyGuides::PartComponent.new(part: part(step, **content)))
    end
end
