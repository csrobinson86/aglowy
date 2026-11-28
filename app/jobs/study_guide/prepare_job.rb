# Hourly from config/recurring.yml, at minute 15 so it doesn't start with the other weekly jobs, so each person with the
# study guide on gets their run in their 3am hour, by their own clock (docs/design/study-guide.md, The weekly job; Trap
# 6): their first try on their own Monday, and a retry in the same hour each day after for a week still missing parts,
# until it ends there. Only heads and adults somewhere; someone who isn't one any more keeps the setting and is skipped.
# The hourly run only queues a job for each person who's due, on ai_batch, whose own worker keeps these long requests
# from holding up anything else; one that fails is kept by Solid Queue and the rest still run, and one that can't be
# queued is reported and the rest still are. With a person, only theirs: the hourly run and turning the setting on
# enqueue it.
class StudyGuide::PrepareJob < ApplicationJob
  # The hourly run itself stays on default: it picks people by the hour it runs in, so it mustn't wait behind them.
  queue_as { arguments.any? ? :ai_batch : :default }

  def perform(user = nil)
    return user.prepare_this_weeks_study_guide if user

    each_reporting_failures(User.with_study_guide_on.head_or_adult_somewhere.at_local_hour(3), &:prepare_study_guide_later)
  end
end
