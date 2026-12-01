# Whether and how much a person may use AI: the terms they accepted (docs/design/ai.md, First use), which AI features
# their seats allow, and their per-person daily limits, counted from their uses in their own zone (safety measure 9).
module User::AiLimited
  extend ActiveSupport::Concern

  # The purposes whose daily limit is the person's, counted from Ai::Use rows. Family study drafts count per household,
  # by status; the household AI features and the study guide count chats.
  PER_PERSON_PURPOSES = %w[ personal_study meeting_part daily_brief ].freeze

  included do
    has_many :ai_acceptances, class_name: "Ai::Acceptance", dependent: :delete_all
    has_many :ai_uses, class_name: "Ai::Use", dependent: :delete_all
  end

  # Turned on AI drafts at the current version of the terms (docs/design/ai.md, First use).
  def accepted_ai_terms?
    ai_acceptances.exists?(version: Rails.configuration.x.ai.terms_version)
  end

  # The acceptance, or an unsaved one with an error when the box wasn't ticked. Accepting again finds the first one.
  # A new one asks for this week's AI work in their households (prepare_ai_weeks_later).
  def accept_ai_terms(understood:)
    ai_acceptances.create_or_find_by(version: Rails.configuration.x.ai.terms_version) { it.understood = understood }.tap do
      prepare_ai_weeks_later if it.previously_new_record?
    end
  end

  # Where midnight is for their per-person AI limits: their own time zone, else their oldest active membership's
  # household's, else UTC. Never the household of the current request, so switching households can't restart the day.
  def limit_time_zone
    time_zone || memberships.active.order(:created_at, :id).first&.household&.time_zone || "UTC"
  end

  # Today's uses of +purpose_name+ left, counted from their uses, never the questions, drafts or writings, so deleting
  # one can't give any back (docs/design/personal-study.md, Traps).
  def ai_uses_left_today(purpose_name)
    raise ArgumentError, "#{purpose_name} isn't counted per person from its uses" unless purpose_name.in?(PER_PERSON_PURPOSES)

    used = ai_uses.where(purpose: purpose_name).since(Time.current.in_time_zone(limit_time_zone).beginning_of_day).count
    [ Ai::Purpose.find(purpose_name).daily_limit - used, 0 ].max
  end

  # Head or adult in any active household, or a child with a head's grant in any of them: personal study is the
  # person's, not one household's (docs/design/personal-study.md, Who can do what).
  def may_ask_study_ai?
    memberships.active.merge(Membership.where(role: %w[ head adult ]).or(Membership.child.with_study_ai_grant)).exists?
  end

  # Head or adult in any active household. Meeting parts are the person's, not one household's, and children never get
  # AI help with them (docs/design/meeting-parts.md, Who can do what).
  def may_prepare_parts_with_ai?
    head_or_adult_somewhere?
  end

  # Head or adult in any active household. The daily brief is the person's, not one household's, and children have none
  # (docs/design/daily-brief.md, Who can do what).
  def may_have_daily_brief?
    head_or_adult_somewhere?
  end

  # Head or adult in any active household. The study guide is the person's, not one household's, and children have none
  # (docs/design/study-guide.md, Who can do what).
  def may_have_study_guide?
    head_or_adult_somewhere?
  end

  private
    # Each household where they're an active head or adult, with the helper on and no game this week, can have its
    # listening game now, and each with Get ready on its week's cards. Once every transaction commits, so the job's
    # worker sees the acceptance, and never if one rolls back (docs/design/listening-game.md, When it runs;
    # docs/design/meeting-prep.md, The owner).
    def prepare_ai_weeks_later
      ActiveRecord.after_all_transactions_commit do
        households = Household.where(id: memberships.active.where(role: %w[ head adult ]).select(:household_id))
          .includes(:meeting_helper, :meeting_prep)
        households.select(&:listening_game_due?).each(&:prepare_listening_game_later)
        households.select(&:meeting_prep?).each(&:prepare_meeting_prep_later)
      end
    end
end
