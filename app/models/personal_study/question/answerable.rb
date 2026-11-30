# Answering a question in the background (docs/design/personal-study.md, Asking), through the steps of Ai::Requestable,
# in the study's chat so follow-ups build on earlier answers. This holds only what's the question's own: what's sent,
# the answer's checks, and its ending, which replaces the study's counts and sources, then the question.
module PersonalStudy::Question::Answerable
  extend ActiveSupport::Concern

  include Ai::Requestable

  ANSWER_FIELDS = %w[ not_found not_found_note paragraphs next_questions ].freeze
  MAX_PARAGRAPHS = 5
  MAX_NEXT_QUESTIONS = 3
  # Each paragraph (docs/design/personal-study.md, PersonalStudy::Question). The schema only describes it.
  TEXT_MAX = 600
  YOUNG_READER = "The reader is young: write simply, for a young reader.".freeze

  private
    def request_job = PersonalStudy::AnswerQuestionJob
    def typed_text = prompt

    # Only what the person typed, and who's reading (docs/design/ai.md, safety measure 7).
    def sent_text
      [ prompt, (YOUNG_READER if young_reader?) ].compact.join("\n\n")
    end

    # Off topic is settled before this. Any other answer needs a paragraph or a not_found note after the checks.
    def finish_checked(reply)
      answer = checked_answer(reply)
      return finish("failed") if answer["paragraphs"].none? && answer["not_found_note"].blank?

      finish "answered", answer:, sources: kept_sources(reply)
    end

    # The reply's fields without blank or overlong paragraphs (removed before any other check), web addresses or
    # copied sentences.
    def checked_answer(reply)
      fields = reply.parsed.slice(*ANSWER_FIELDS)
      fields["not_found"] = fields["not_found"] == true
      fields["not_found_note"] = fields["not_found"] ? fields["not_found_note"].to_s : ""
      fields["paragraphs"] = strings(fields["paragraphs"], max: TEXT_MAX).first(MAX_PARAGRAPHS)
      fields["next_questions"] = strings(fields["next_questions"]).first(MAX_NEXT_QUESTIONS)

      fields = copy_checked(Ai::ScriptureFilter.keep(fields), reply)
      fields.merge("paragraphs" => fields["paragraphs"].compact_blank, "next_questions" => fields["next_questions"].compact_blank)
    end

    def strings(value, max: nil)
      Array(value).select { it.is_a?(String) && it.strip.present? && (max.nil? || it.length <= max) }
    end

    # An answer's pages join the study's counts and sources first: the page stops listening once the question it
    # listens on is replaced.
    def broadcast_finished
      if answered?
        %w[ counts sources ].each do |part|
          broadcast_replace_to self, target: [ personal_study, part ],
            html: ApplicationController.render(partial: "personal_studies/#{part}", locals: { personal_study: })
        end
      end
      broadcast_replace_to self, target: self, partial: "personal_studies/questions/question", locals: { question: self }
    end

    # The progress lines, at +step+, to the question's own stream (turbo_stream_from the question), never a household's.
    def progress(step, pages: nil)
      broadcast_update_to self, target: [ self, :progress ], html: ApplicationController.render(partial: "family_studies/drafts/progress", locals: { step:, pages:, thing: "answer" })
    end
end
