# Writing a draft in the background (docs/design/family-studies.md, FamilyStudy::Draft) through Ai::Requestable: its
# hooks, and the checks in docs/design/ai.md before anyone sees a word of the reply. Only progress lines stream while it
# runs; the checked result replaces the panel once, and never over a Stop.
module FamilyStudy::Draft::Writable
  extend ActiveSupport::Concern
  include Ai::Requestable

  MINIMUM_POINTS = 2
  # Every string in the reply (docs/design/family-studies.md, FamilyStudy::Draft). The schema only describes it.
  TEXT_MAX = 300
  OUTLINE_TEXT = %w[ title children closing ].freeze
  SECTION_TEXT = %w[ scripture question ].freeze
  POINT_TEXT = %w[ heading scripture question ].freeze

  private
    def request_job = FamilyStudy::WriteDraftJob
    def typed_text = prompt

    # Only what the person typed and the options they chose (docs/design/ai.md, safety measure 7).
    def sent_text
      [ prompt, "", "Length: #{length_minutes} minutes.", ("Include one activity for young children." if young_children?) ].compact.join("\n")
    end

    def finish_checked(reply)
      outline = checked_outline(reply)
      return finish("failed") if outline["points"].size < MINIMUM_POINTS

      finish "drafted", outline:, sources: kept_sources(reply)
    end

    # The reply's fields with bad references, web addresses and copied sentences gone, and any point left empty.
    def checked_outline(reply)
      fields = Ai::ScriptureFilter.keep(shaped(reply.parsed))
      fields = copy_checked(fields, reply)
      fields["points"] = fields["points"].select { it["heading"].present? || it["question"].present? }
      young_children? ? fields : fields.except("children")
    end

    # The outline's own shape. A field that isn't a string, or is longer than TEXT_MAX, is dropped, and the fields
    # beside it stay.
    def shaped(parsed)
      strings(parsed, OUTLINE_TEXT)
        .merge("opening" => strings(parsed["opening"], SECTION_TEXT), "points" => Array(parsed["points"]).grep(Hash).map { strings(it, POINT_TEXT) })
    end

    def strings(hash, keys)
      hash = {} unless hash.is_a?(Hash)
      keys.index_with { hash[it].is_a?(String) && hash[it].length <= TEXT_MAX ? hash[it] : "" }
    end

    # They count by status (FamilyStudy::Draft::COUNTED_STATUSES) and have no Ai::Use, so nothing is given back.
    def give_back_use
    end

    def broadcast_finished
      broadcast_replace_to self, target: :ai_panel, renderable: FamilyStudies::AiPanelComponent.new(household:, user:, draft: self, open: true)
    end

    # The progress lines, at +step+ (with the pages the search found, once known), to the draft's own stream (turbo_stream_from the draft), never a household's.
    # Rendered here, since a broadcast's partial is also given the draft, which the lines never show.
    def progress(step, pages: nil)
      broadcast_update_to self, target: [ self, :progress ], html: ApplicationController.render(partial: "family_studies/drafts/progress", locals: { step:, pages: })
    end
end
