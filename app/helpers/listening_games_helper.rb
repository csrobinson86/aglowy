module ListeningGamesHelper
  # "November 9–15, 2026", or "November 30 – December 6, 2026" across two months.
  def listening_game_week(week_of)
    sunday = week_of + 6.days
    week_of.month == sunday.month ? "#{l(week_of, format: :month_day)}–#{sunday.day}, #{sunday.year}" : "#{l(week_of, format: :month_day)} – #{l(sunday, format: :month_day_year)}"
  end
end
