# Hourly from config/recurring.yml, so each household with the meeting helper on gets its run at 2am where it lives:
# this week's listening game (docs/design/listening-game.md, When it runs). At 2am UTC, a household in New York with a
# Monday meeting would always find its week's meeting passed. A week that failed tries again the next day, until its
# midweek meeting has passed. The hourly run only queues a job for each household that's due, on ai_batch, whose own
# worker keeps these long requests from holding up anything else; one that fails is kept by Solid Queue and the rest
# still run, and one that can't be queued is reported and the rest still are. With a household, only that one's week:
# the hourly run, turning the helper on and accepting the AI terms enqueue it.
class ListeningGame::PrepareJob < ApplicationJob
  # The hourly run itself stays on default: it picks households by the hour it runs in, so it mustn't wait behind them.
  queue_as { arguments.any? ? :ai_batch : :default }

  def perform(household = nil)
    return household.prepare_this_weeks_listening_game if household

    each_reporting_failures(Household.joins(:meeting_helper).at_local_hour(2), &:prepare_listening_game_later)
  end
end
