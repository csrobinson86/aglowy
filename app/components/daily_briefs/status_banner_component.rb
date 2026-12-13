# frozen_string_literal: true

# The Banners above the brief (docs/design/daily-brief.md, The brief, its states; frame brief-base.png): an earlier
# day's brief, with when today's is ready or, once it's past ready-by, Prepare today's brief; and, with no written
# writing, a newest writing that ended without a brief (failed, flagged, off topic or stopped), with Try again on today's
# brief while writings are left. It can draw both. +today+ is the date the page reads once.
class DailyBriefs::StatusBannerComponent < ApplicationComponent
  attr_reader :brief, :plan, :household

  def initialize(brief:, plan:, today:, household:)
    @brief, @plan, @today, @household = brief, plan, today, household
  end

  def render? = earlier? || unwritten.present?

  # The page never finds a later day's brief, so one that isn't today's is an earlier day's.
  def earlier? = !brief.today?(@today)

  def unwritten
    brief.latest_writing if brief.writing.nil? && brief.latest_writing&.status.in?(DailyBrief::Writing::UNWRITTEN_STATUSES)
  end

  def try_again? = !earlier? && brief.writings_left.positive?

  def unwritten_scheme = unwritten.stopped? ? :default : :warning

  # What the Banner says over the parts from the plan.
  def unwritten_message
    reason = case unwritten.status
    when "failed" then "Couldn't write today's brief with AI this time."
    when "stopped" then "Writing today's brief was stopped."
    else "The AI couldn't write a brief from this plan."
    end
    "#{reason} Here are the parts from your plan."
  end

  def weekday = l(brief.on, format: :weekday)
end
