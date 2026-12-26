module DailyBriefsHelper
  # The day's flow under the thread: [text, the section's anchor] for each section the writing wrote, in the brief's
  # order (frame brief-today.png).
  def brief_flow(brief, writing)
    brief.shown_sections.filter_map do |name|
      case name
      when :daily_text then [ "Daily text", "daily-brief-daily-text" ]
      when :reading then writing.reading_passage&.then { [ it, "daily-brief-reading" ] }
      when :quality then writing.quality_name&.then { [ it, "daily-brief-quality" ] }
      when :appreciation then ([ brief.appreciation_area.name, "daily-brief-appreciation" ] if writing.section(:appreciation))
      when :focus then ([ "Your focus", "daily-brief-focus" ] if writing.section(:focus))
      when :faith then writing.faith_example_names&.then { [ it, "daily-brief-faith" ] }
      end
    end
  end

  # The writing has 3 or 4 evening questions (The reply).
  NUMBER_WORDS = %w[ no one two three four ].freeze

  # "Four questions to end the day": the count follows the writing (This evening).
  def evening_title(count)
    "#{NUMBER_WORDS.fetch(count, count.to_s).capitalize} #{"question".pluralize(count)} to end the day"
  end

  # "6:00 PM", when the evening questions open in the person's zone.
  def evening_opens_at
    l(Time.current.change(hour: DailyBrief::EVENING_OPENS_AT), format: :clock_with_meridiem)
  end

  # The section an evening question looks back on, by its name in the brief: the quality's own name, the appreciation
  # focus area's. The AI's own word, escaped, for one it named differently; nothing for none.
  def evening_from(brief, writing, from)
    case from
    when "daily_text" then "Daily text"
    when "reading" then "Bible reading"
    when "quality" then writing.quality_name || brief.quality_area&.name
    when "appreciation" then brief.appreciation_area&.name
    when "focus" then "Your focus"
    when "faith" then "Imitate their faith"
    else from.presence
    end
  end

  # "From this morning": a row for each section the writing wrote, its label beside a few words of what it held.
  def morning_rows(brief, writing)
    row = DailyBriefs::SectionComponent::Row
    brief.shown_sections.filter_map do |name|
      case name
      when :daily_text then row.new(label: "Daily text", text: writing.section(:daily_text)&.dig("reference"))
      when :reading then row.new(label: "Bible reading", text: writing.section(:reading)&.values_at("passage", "title")&.compact_blank&.join(" · "))
      when :quality then row.new(label: "Quality", text: writing.quality_name)
      when :appreciation then row.new(label: brief.appreciation_area.name, text: writing.section(:appreciation)&.dig("title"))
      when :focus then (row.new(label: "Your focus", text: brief.role_areas.map(&:name).join(", ")) if writing.section(:focus))
      when :faith then row.new(label: "Imitate their faith", text: writing.faith_example_names)
      end
    end
  end

  # A reference as Action Text stores a scripture link, for Keep in Notes' body (docs/design/scripture-links.md).
  def scripture_attachment(reference)
    content_tag(ActionText::Attachment.tag_name, nil, sgid: reference.attachable_sgid, "content-type": reference.attachable_content_type)
  end

  # A section's title for Keep in Notes' body, each part that's a whole reference, "Matthew 16" in "Matthew 16 · Title",
  # a scripture link: Bible::Linker links a chapter and verse only, so a whole chapter would stay text.
  def note_title(title)
    safe_join(title.to_s.split(" · ").map { |part| Bible::Reference.parse(part)&.then { scripture_attachment(it) } || part }, " · ")
  end
end
