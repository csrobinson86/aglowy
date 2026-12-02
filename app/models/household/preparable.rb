# The rules for asking the AI for a household's week, shared by Get ready and the listening game
# (docs/design/listening-game.md, The weekly research job; docs/design/meeting-prep.md, The weekly AI job): who owns the
# request, the daily limit, the claim, what a failed request leaves, and the checks on a reply.
module Household::Preparable
  extend ActiveSupport::Concern

  private
    # The first active head or adult who has accepted the AI terms: the person who turned the feature on, then the heads,
    # then the adults, oldest membership first. Never a child, or someone who has left.
    def ai_owner(enabled_by_id)
      owners = memberships.active.where(role: %w[ head adult ]).by_role.includes(:user).map(&:user).select(&:accepted_ai_terms?)
      owners.find { it.id == enabled_by_id } || owners.first
    end

    # Fewer than the purpose's daily limit of requests today where the household lives.
    def ai_requests_left_today?(purpose)
      chats.where(purpose: purpose.name, created_at: today.in_time_zone(time_zone)..).count < purpose.daily_limit
    end

    # Under the household's lock: this run's claim, and the chat, made here so the next run's count sees it, as
    # [claim, chat]; nil while another run's claim is held. The chat is the owner's, in this household.
    def claim_week(preparations, week_of, owner:, purpose:)
      claim = preparations.find_or_initialize_by(week_of:).take or return
      [ claim, chats.create!(user: owner, purpose: purpose.name) ]
    end

    # A failed request lets the claim go, so the next daily run tries again, and its chat goes, even when its claim was
    # taken over, so it doesn't count towards the daily limit (docs/design/ai.md, safety measure 9).
    def releasing_claim_on_failure(claim, chat)
      yield
    rescue StandardError
      with_lock do
        claim.release
        chat.destroy!
      end
      raise
    end

    # [fields, copy_check, pages]: the reply's parsed fields, the copy check for them, and the pages that pass
    # Ai::SourceLink. Nil for an off-topic reply.
    def ai_reply(chat, *question)
      purpose = Ai::Purpose.find(chat.purpose)
      reply = chat.ask_within_purpose(purpose.sent_text(*question))
      return if reply.off_topic?

      copy_check = Ai::CopyCheck.new(citations: reply.sources, overlap_words: purpose.copy_overlap_words, quote_max_words: purpose.quote_max_words)
      [ reply.parsed, copy_check, Ai::SourceLink.keep(reply.sources, search_results: reply.search_results, allowed_hosts: purpose.allowed_hosts) ]
    end
end
