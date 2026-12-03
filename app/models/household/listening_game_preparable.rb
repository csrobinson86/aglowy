# Asking the AI for a week's listening game cards (docs/design/listening-game.md, The weekly research job). Nothing here
# fetches jw.org or wol.jw.org: the program's address goes into the question as text (Trap 1), and only the title and
# link of each page the AI used are kept.
module Household::ListeningGamePreparable
  extend ActiveSupport::Concern
  include Household::Preparable

  included do
    # Their rounds, cards and sources go with them (on_delete: :cascade).
    has_many :listening_games, dependent: :delete_all
    has_many :listening_game_preparations, class_name: "ListeningGame::Preparation", dependent: :delete_all
  end

  # The saved game, or nil when the week has one already, another run holds its claim, the household has had its
  # requests for today, or the reply had no usable round. :not_allowed, before any claim, chat or request, when no head
  # or adult here has accepted the AI terms. The claim is taken under the household's lock, which is released before the
  # request goes out (When it runs).
  def prepare_listening_game(week_of)
    claimed = with_lock { claim_listening_game(week_of) }
    claimed.is_a?(Array) ? ask_for_listening_game(*claimed) : claimed
  end

  # This week's game, unless the helper is off, the week has one, or its midweek meeting has passed.
  def prepare_this_weeks_listening_game(now = Time.current)
    prepare_listening_game(listening_game_week(now)) if listening_game_due?(now)
  end

  def prepare_listening_game_later
    ListeningGame::PrepareJob.perform_later(self)
  end

  def listening_game_due?(now = Time.current)
    week_of = listening_game_week(now)
    meeting_helper? && week_of.present? && !listening_games.exists?(week_of:)
  end

  # A week's game with its sources, rounds and cards, or nil while there's none (docs/design/listening-game.md, Models).
  def listening_game_for(week_of)
    listening_games.preloaded.find_by(week_of:)
  end

  # Whether a head or adult here has accepted the AI terms, so the job can ask for cards (What it asks).
  def listening_game_owner?
    ai_owner(meeting_helper&.enabled_by_id).present?
  end

  # The rounds of a week's game for one helper step, in order, with their cards: none while the week has no game or
  # the step no rounds, so the step stays as it is (docs/design/listening-game.md, Pages, A step).
  def listening_rounds(week_of, step)
    ListeningGame::Round.where(listening_game: listening_games.where(week_of:), step:).order(:position).includes(:cards)
  end

  private
    # The Monday of this week's midweek meeting where the household lives (Trap 7), or nil once it has ended or before
    # meeting times are set.
    def listening_game_week(now)
      meeting = this_weeks_midweek_meeting(now)
      meeting.week_of if meeting && meeting.ends_at > now
    end

    # Under the household's lock: no game yet, an owner who has accepted the AI terms, fewer than the purpose's daily
    # limit of requests today where the household lives, and no other run's claim. Then this run's claim, and the chat,
    # made here so the next run's count sees it. The chat is the owner's, in this household.
    def claim_listening_game(week_of)
      return if listening_games.exists?(week_of:)
      owner = ai_owner(meeting_helper&.enabled_by_id) or return :not_allowed
      purpose = Ai::Purpose.find("listening_game")
      return unless ai_requests_left_today?(purpose)

      claim_week(listening_game_preparations, week_of, owner:, purpose:)
    end

    # Saved, and the claim let go, under the lock and only while the claim is still this run's: a run whose claim was
    # taken over saves nothing and leaves the newer claim. A failed request or a reply with nothing usable lets it go
    # too, so the next daily run tries again. A failed request's chat goes (releasing_claim_on_failure); a reply with
    # nothing usable counts towards the daily limit.
    def ask_for_listening_game(claim, chat)
      releasing_claim_on_failure(claim, chat) do
        game = listening_game_from_ai(chat, week_of: claim.week_of)
        with_lock { game&.save! if claim.release }
        game if game&.persisted?
      end
    end

    def listening_game_from_ai(chat, week_of:)
      reply = ai_reply(chat, week_of) or return
      fields, copy_check, sources = reply
      ListeningGame.build_from_reply(fields, sources:, copy_check:, household: self, week_of:, chat:)
    end
end
