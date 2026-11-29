# Writing a daily brief in the background (docs/design/daily-brief.md, How a writing runs) through Ai::Requestable: its
# hooks, and the checks in The reply before anyone sees a word of it. Before each request it sends, a short read under
# the person's lock makes sure the plan isn't paused and the writing hasn't been stopped (Trap 12); the lock is never held
# across a request. A pause stops the writing, so while the reply streams it's noticed as a Stop is. Only progress lines
# stream while it runs, never the reply's text, and a written ending refreshes the brief's page (Trap 9).
module DailyBrief::Writing::Writable
  extend ActiveSupport::Concern
  include Ai::Requestable

  # Every string in the reply (docs/design/daily-brief.md, The reply). The schema only describes it.
  TEXT_MAX = 300
  THREAD_MAX = 200
  DAILY_TEXT = %w[ reference happening teaches apply apply_scripture ].freeze
  READING = %w[ passage title ].freeze
  LOOK_FOR = %w[ verses text ].freeze
  QUALITY = %w[ name what what_scripture jesus jesus_scripture today ].freeze
  APPRECIATION = %w[ title seen scripture think ].freeze
  FOCUS = %w[ action scripture ].freeze
  EXAMPLE = %w[ name lesson scriptures ].freeze
  CHILDREN = %w[ ask today ].freeze
  EVENING = %w[ text from ].freeze
  # Fields holding one reference, and the one holding several, which go through Bible::Reference.parse (check 3).
  REFERENCE_FIELDS = %w[ reference apply_scripture passage verses what_scripture jesus_scripture scripture ].freeze
  REFERENCE_LISTS = %w[ scriptures ].freeze
  # A look-for, a faith example or an evening question with nothing left in this field after the checks is dropped.
  # Focus rows stay in place, each beside its focus area.
  ITEM_NEEDS = { "look_for" => "text", "examples" => "name", "evening" => "text" }.freeze
  # The plan's section each reply field needs; quality and appreciation need a focus area of their kind instead.
  PLAN_SECTIONS = { "daily_text" => :daily_text, "reading" => :reading, "faith" => :faith_example, "children" => :children, "evening" => :evening }.freeze
  # The brief's own sections, two of which, with the thread, make a writing (check 5).
  BRIEF_SECTIONS = %w[ daily_text reading quality appreciation focus faith ].freeze

  private
    def request_job = DailyBrief::WriteJob
    def typed_text = purpose.typed_text(daily_brief)
    def sent_text = purpose.sent_text(daily_brief)

    # Still writing, and the person's plan isn't paused, read under the lock Plan#pause takes. Otherwise it ends stopped,
    # if nothing else ended it first, and nothing is sent.
    def may_send?
      sendable = user.with_lock { self.class.writing.exists?(id) && !daily_brief.paused? }
      sendable || stop.then { false }
    end

    # Off topic is settled before this. Then the checks in order (docs/design/daily-brief.md, The reply): copies and
    # links, references, the day's text only when its page is among the sources, and the thread and two sections.
    def finish_checked(reply)
      fields = Ai::ScriptureFilter.new(scripture_fields: REFERENCE_FIELDS, list_fields: REFERENCE_LISTS).keep(fields_from(reply.parsed))
      fields = without_empty(copy_checked(fields, reply))
      sources = kept_sources(reply)
      fields.delete("daily_text") unless sources.any? { it[:url] == daily_brief.daily_text_url }
      return finish("failed") if fields["thread"].blank? || (fields.keys & BRIEF_SECTIONS).size < 2

      finish "written", result: fields, sources: sources
    end

    # The reply's fields as strings, each 300 characters at most, for the sections this brief has: one focus row per
    # role focus area, up to 3 look-fors, 2 examples and 4 evening questions.
    def fields_from(parsed)
      reading, faith = fields_in(parsed["reading"]), fields_in(parsed["faith"])

      { "thread" => string(parsed["thread"], THREAD_MAX),
        "daily_text" => strings(parsed["daily_text"], DAILY_TEXT),
        "reading" => strings(reading, READING).merge("look_for" => items(reading["look_for"], LOOK_FOR, 3)),
        "quality" => strings(parsed["quality"], QUALITY),
        "appreciation" => strings(parsed["appreciation"], APPRECIATION),
        "focus" => items(parsed["focus"], FOCUS, daily_brief.role_areas.size),
        "faith" => strings(faith, %w[ for_me ]).merge("examples" => items(faith["examples"], EXAMPLE, 2)),
        "children" => strings(parsed["children"], CHILDREN),
        "evening" => items(parsed["evening"], EVENING, 4) }.select { |name, _| name == "thread" || wanted?(name) }
    end

    # A section that's off in the plan is ignored.
    def wanted?(name)
      case name
      when "quality" then daily_brief.quality_area.present?
      when "appreciation" then daily_brief.appreciation_area.present?
      when "focus" then daily_brief.role_areas.any?
      else daily_brief.section?(PLAN_SECTIONS.fetch(name))
      end
    end

    def fields_in(value) = value.is_a?(Hash) ? value : {}

    # A field that isn't a string, or is longer than its most (TEXT_MAX, or THREAD_MAX for the thread), is dropped, and
    # the fields beside it stay.
    def string(value, most = TEXT_MAX) = value.is_a?(String) && value.length <= most ? value : ""

    def strings(value, keys)
      fields_in(value).then { |fields| keys.index_with { string(fields[it]) } }
    end

    def items(value, keys, most)
      Array(value).grep(Hash).first(most).map { strings(it, keys) }
    end

    # Without blank strings, items missing what they need, or sections the checks left empty.
    def without_empty(value)
      case value
      when Hash then value.to_h { |key, field| [ key, ITEM_NEEDS.key?(key) ? without_empty(field).select { it[ITEM_NEEDS[key]] } : without_empty(field) ] }.compact_blank
      when Array then value.map { without_empty(it) }.then { it.all?(&:blank?) ? [] : it }
      else value.presence
      end
    end

    # The page then shows the brief as it is. A Stop already redrew it, and the job it stopped writes no ending.
    def broadcast_finished
      broadcast_refresh_to self
    end

    # The progress lines, at +step+, to the writing's own stream (turbo_stream_from the writing), never a household's.
    def progress(step, pages: nil)
      broadcast_update_to self, target: [ self, :progress ], html: ApplicationController.render(partial: "family_studies/drafts/progress", locals: { step:, pages:, thing: "brief" })
    end
end
