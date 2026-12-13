# frozen_string_literal: true

# The brief's sections (docs/design/daily-brief.md, The brief; frames brief-today.png and brief-base.png), one
# DailyBriefs::SectionComponent for each of brief.shown_sections, in its order: the AI's words from the newest written
# writing where it wrote that section, and the parts from the brief's own copy of the plan where it didn't. The Daily
# text keeps the AI's words only when it read that day's page (check 4); otherwise it's the link alone. A section with
# nothing to show isn't drawn. The page draws them, and Keep in Notes writes them into the note. Every AI field is
# escaped, and every scripture is a link made by Bible::Reference, never by the AI.
class DailyBriefs::BriefComponent < ApplicationComponent
  attr_reader :brief, :writing

  def initialize(brief:, writing: nil)
    @brief, @writing = brief, writing
  end

  def sections
    named_sections.values
  end

  # Quality and appreciation sit side by side.
  def pair
    sections_in(:quality, :appreciation)
  end

  def sections_in(*names)
    named_sections.values_at(*names).compact
  end

  private
    # Adding a section is a name in DailyBrief::SECTION_ORDER, its rule in DailyBrief#shown_section?, and its builder here.
    def named_sections
      @named_sections ||= brief.shown_sections.index_with { send(:"#{it}_section") }
    end

    def written(name)
      writing&.section(name)
    end

    def daily_text_section
      text = written(:daily_text)
      DailyBriefs::SectionComponent.new(kicker: "Daily text", title: text&.dig("reference") || l(brief.on, format: :weekday_month_day),
        link: brief_link("Open #{text ? "today's text" : "the Daily text"} on wol.jw.org", brief.daily_text_url, "the text and its comment are read there"),
        rows: text ? [ brief_row("What's happening", text["happening"]), brief_row("What it teaches me about Jehovah", text["teaches"]),
                       brief_row("How I can use it today", text["apply"], brief_references(text["apply_scripture"])) ] : [])
    end

    def reading_section
      day = brief.day
      if (reading = written(:reading))
        chapter = passage_chapter(reading["passage"])
        DailyBriefs::SectionComponent.new(kicker: [ "Bible reading", ("from #{day.reading}" if day.reading.present?) ].compact.join(" · "),
          id: "daily-brief-reading", title: [ reading["passage"], reading["title"] ].compact.join(" · ").presence || day.reading.presence || "Today's reading",
          link: (brief_link("Read #{chapter} on jw.org", chapter.jw_url, "what to look for as you read:") if chapter),
          rows: Array(reading["look_for"]).map { brief_row(verses_label(it["verses"]), it["text"]) })
      else
        DailyBriefs::SectionComponent.new(kicker: "Bible reading", title: day.reading, id: "daily-brief-reading", rows: [
          brief_row("From your week", brief.reading_start ? "Pick up where you left off, or start at" : "Pick up where you left off, or choose a chapter.",
                    [ brief.reading_start ].compact) ])
      end
    end

    # A linked goal goes under the section's last row, its thing to do today.
    def quality_section
      area = brief.quality_area
      note = linked_goal_note(area)
      if (quality = written(:quality))
        DailyBriefs::SectionComponent.new(kicker: area.name, title: quality["name"] || area.name, id: "daily-brief-quality", rows: [
          brief_row("What it is", quality["what"], brief_references(quality["what_scripture"])),
          brief_row("How Jesus showed it", quality["jesus"], brief_references(quality["jesus_scripture"])), brief_row("One way today", quality["today"], note:) ])
      else
        topic = brief.topic_for(area)
        DailyBriefs::SectionComponent.new(kicker: area.name, title: topic || area.name, id: "daily-brief-quality",
          rows: [ brief_row("From your week", topic ? "#{brief.day.name}'s qualities." : area.gives, area.scripture_references, note:) ])
      end
    end

    def appreciation_section
      area = brief.appreciation_area
      note = linked_goal_note(area)
      if (appreciation = written(:appreciation))
        DailyBriefs::SectionComponent.new(kicker: area.name, title: appreciation["title"] || area.name, id: "daily-brief-appreciation", rows: [
          brief_row("Seen today", appreciation["seen"], brief_references(appreciation["scripture"])), brief_row("Think about", appreciation["think"], note:) ])
      else
        DailyBriefs::SectionComponent.new(kicker: area.name, title: brief.topic_for(area) || "One thing to thank him for", id: "daily-brief-appreciation",
          rows: [ brief_row("Think about", "What did I see of him in my reading today?", area.scripture_references, note:) ])
      end
    end

    # "Your focus today": one row per role focus area, in the plan's order, the AI's where it wrote one, each with its
    # linked goal under it, from Aglowy's own data.
    def focus_section
      focus = written(:focus)
      DailyBriefs::SectionComponent.new(kicker: "Your focus today", title: focus ? "One thing in each role" : "From your plan", id: "daily-brief-focus",
        rows: brief.role_areas.each_with_index.map { |area, index|
          note = linked_goal_note(area)
          if (row = focus&.dig(index)&.presence)
            brief_row(area.name, row["action"], brief_references(row["scripture"]), note:)
          else
            brief_row(area.name, (topic = brief.topic_for(area)) ? "#{topic}." : area.gives, area.scripture_references, note:)
          end })
    end

    def faith_section
      if (faith = written(:faith))
        DailyBriefs::SectionComponent.new(kicker: "Imitate their faith", id: "daily-brief-faith",
          title: writing.faith_example_names || brief.day.examples.presence || "For me",
          rows: Array(faith["examples"]).map { brief_row(it["name"], it["lesson"], brief_references(it["scriptures"])) } + [ brief_row("For me", faith["for_me"]) ])
      else
        DailyBriefs::SectionComponent.new(kicker: "Imitate their faith", title: brief.day.examples, id: "daily-brief-faith",
          rows: [ brief_row("From your week", "#{brief.day.name}'s examples.") ])
      end
    end

    def linked_goal_note(area)
      brief.linked_goals[area.id]&.then { goal_note(it) }
    end

    # "Your goal: Qualify as a ministerial servant · next step: Ask an elder where I can help", or the goal alone when
    # every step is done.
    def goal_note(goal)
      [ "Your goal: #{goal.title}", goal.progress.next_step&.then { "next step: #{it.title}" } ].compact.join(" · ")
    end

    def brief_row(label, text, references = [], note: nil)
      DailyBriefs::SectionComponent::Row.new(label:, text:, references:, note:)
    end

    def brief_link(text, href, note)
      DailyBriefs::SectionComponent::Link.new(text:, href:, note:)
    end

    # The references in a writing's scripture field, one or several separated by semicolons. The checks kept only ones
    # that parse, so each becomes a scripture link made by Bible::Reference, never by the AI.
    def brief_references(text)
      text.to_s.split(";").filter_map { Bible::Reference.parse(it) }
    end

    # "Verse 21" or "Verses 21-23", for a look-for in the day's reading; "Look for" when it names no verse, as a whole
    # chapter doesn't.
    def verses_label(text)
      verses = Bible::Reference.parse(text)&.then { it.to_s.split(":").last if it.first_verse } or return "Look for"
      verses.match?(/\D/) ? "Verses #{verses}" : "Verse #{verses}"
    end

    # The chapter a passage is in, as a reference to link: "Matthew 16" for "Matthew 16:21-23".
    def passage_chapter(text)
      Bible::Reference.parse(text)&.then { Bible::Reference.new(book: it.book, chapter: it.chapter) }
    end
end
