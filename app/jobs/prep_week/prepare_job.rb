# Hourly from config/recurring.yml, at minute 30 so it doesn't start with the listening game's, so each household with
# Get ready on gets its run at 3am where it lives: its first try at 3am on its own Monday, and a retry at 3am every day
# after while a part still missing a card has its meeting ahead (docs/design/meeting-prep.md, The weekly AI job; Trap
# 7). The hourly run only queues a job for each household that's due, on ai_batch, whose own worker keeps these long
# requests from holding up anything else; one that fails is kept by Solid Queue and the rest still run, and one that
# can't be queued is reported and the rest still are. With a household, only that one's week: the hourly run, turning
# Get ready on and accepting the AI terms enqueue it.
class PrepWeek::PrepareJob < ApplicationJob
  # The hourly run itself stays on default: it picks households by the hour it runs in, so it mustn't wait behind them.
  queue_as { arguments.any? ? :ai_batch : :default }

  def perform(household = nil)
    return household.prepare_this_weeks_meeting_prep if household

    each_reporting_failures(Household.joins(:meeting_prep).at_local_hour(3), &:prepare_meeting_prep_later)
  end
end
