# What a child does in Today's meeting: marks, the listening game's finds, her answer, drawings, and the questions a
# parent asks after (docs/design/meeting-helper.md, Models; docs/design/listening-game.md, MeetingNote::Find and
# MeetingNote::Answer). The note itself, its outline, parts, gems and week, stays in MeetingNote.
module MeetingNote::Helpable
  extend ActiveSupport::Concern

  included do
    has_many :marks, dependent: :delete_all
    # The listening game's finds, each step's in round order (docs/design/listening-game.md, MeetingNote::Find).
    has_many :finds, -> { order(:step, :position) }, dependent: :delete_all
    # Her answer for the Congregation Bible Study (docs/design/listening-game.md, MeetingNote::Answer).
    has_one :answer, dependent: :delete
    # Destroyed one by one, so their images are purged.
    has_many :drawings, dependent: :destroy
  end

  # The meeting helper's steps for this note's kind (docs/design/meeting-helper.md).
  def helper_steps
    MeetingNote::HelperSteps.for(kind)
  end

  # "I heard it!" on a step, by its key. create_or_find_by! leans on the unique index, so a double tap
  # finds the first mark instead of raising.
  def mark(step)
    marks.create_or_find_by!(step: step)
  end

  # Resets the marks, so marked? doesn't answer from ones loaded before.
  def unmark(step)
    marks.where(step: step).delete_all
    marks.reset
  end

  # Reads the loaded marks, so the step dots ask once for the whole note.
  def marked?(step)
    marks.any? { it.step == step }
  end

  # Tapping a card in a round of the listening game. The answer card makes a find, copying the card's label and kind;
  # create_or_find_by! leans on the unique index, so a double tap finds the first (Trap 6). Any other card saves nothing
  # and returns nil: a wrong tap costs nothing.
  def find_card(card)
    return unless card.answer?

    finds.create_or_find_by!(step: card.round.step, position: card.round.position) { it.assign_attributes(card.slice(:label, :kind)) }
  end

  # Reads the loaded finds, like marked?.
  def found?(round)
    finds.any? { it.step == round.step && it.position == round.position }
  end

  # The score for this meeting only (docs/design/listening-game.md, Decisions).
  def found_count
    finds.size
  end

  def finds_for(step)
    finds.select { it.step == step }
  end

  # The finds in the helper's step order; the association's order is by the step's key.
  def finds_in_step_order
    helper_steps.flat_map { finds_for(it.key) }
  end

  # The round a step opens at: the first she hasn't found, or the last once she's found them all.
  def current_round(rounds)
    rounds.find { !found?(it) } || rounds.last
  end

  # Saves her answer, the first or a change. create_or_find_by leans on the unique index, so two first saves at once
  # make one answer. Returns the answer, with errors when it's refused.
  def write_answer(attributes)
    written = MeetingNote::Answer.create_or_find_by(meeting_note: self) { it.assign_attributes(attributes) }
    written.update(attributes) if written.persisted? && !written.previously_new_record?
    written
  end

  # The mark button's words: on the Bible Study step, once she has an answer, "I gave my answer!" / "Gave my answer"
  # instead of "I watched!" (docs/design/listening-game.md, MeetingNote::Answer).
  def mark_label(step)
    answered?(step) ? "I gave my answer!" : step.mark_label
  end

  def marked_label(step)
    answered?(step) ? "Gave my answer" : step.marked_label
  end

  def answered?(step)
    step.answerable? && answer.present?
  end

  # Saves the step's drawing, replacing the one before (whose image Active Storage purges). create_or_find_by
  # leans on the unique index, so two saves at once can't make two; the row lock makes the second replacement wait
  # and reload, so it replaces the first's image instead of both being kept. Returns the drawing, with errors when
  # the image isn't a small PNG. The upload's declared type and file name are dropped, so Active Storage judges the
  # type by the bytes alone: bytes it can't recognise are application/octet-stream, never a PNG (Trap 8).
  def draw(step, upload)
    image = { io: upload.to_io, filename: "drawing" } if upload.present?
    drawing = drawings.create_or_find_by(step: step) { it.image = image }
    drawing.with_lock { drawing.update(image: image) } if drawing.persisted? && !drawing.previously_new_record?
    drawing
  end

  # Reads the loaded drawings, like marked?. A refused first save leaves its unsaved drawing among them.
  def drawn?(step)
    drawings.any? { it.persisted? && it.step == step }
  end

  # True once the child marked, drew, found or wrote anything in Today's meeting. Reads the loaded records, like marked?.
  def helper_used?
    marks.any? || drawings.any?(&:persisted?) || finds.any? || answer.present?
  end

  # Up to three "Talk about it" questions for a parent to ask (docs/design/meeting-helper.md): drawn steps first, then
  # up to two finds and her answer (docs/design/listening-game.md, Pages), then marked steps, each in step order. A drawn
  # step asks about the drawing, never guessing what's in it; a given answer asks about the answer, not the pictures.
  def talk_questions
    drawn = helper_steps.select { drawn?(it.key) }
    marked = helper_steps.select { marked?(it.key) && !drawn?(it.key) && !answered?(it) }
    [ *drawn.map { "Tell me about your drawing of #{it.short_title.downcase}." },
      *finds_in_step_order.first(2).map { "You found #{it.label}. What do you remember about it?" },
      *("Tell me about your answer for paragraph #{answer.paragraph}." if answer),
      *marked.map(&:talk_question) ].first(3)
  end
end
