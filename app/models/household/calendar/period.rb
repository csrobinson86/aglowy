# The week or month the calendar shows around a date (docs/design/calendar.md, The page). Weeks start on Monday, like
# meeting weeks; a month is the 6 weeks from the Monday on or before its 1st.
Household::Calendar::Period = Data.define(:view, :date) do
  self::VIEWS = %w[ week month ].freeze

  def month?
    view == "month"
  end

  def days
    (first_day...first_day + (month? ? 42 : 7)).to_a
  end

  def range
    days.first..days.last
  end

  def in_month?(day)
    day.month == date.month
  end

  # "November 16 – 22, 2026", "November 30 – December 6, 2026", or "November 2026".
  def title
    return I18n.l(date, format: :month_year) if month?

    first, last = range.first, range.last
    if first.year != last.year
      "#{I18n.l(first, format: :month_day_year)} – #{I18n.l(last, format: :month_day_year)}"
    elsif first.month != last.month
      "#{I18n.l(first, format: :month_day)} – #{I18n.l(last, format: :month_day_year)}"
    else
      "#{I18n.l(first, format: :month_day)} – #{I18n.l(last, format: :day_year)}"
    end
  end

  # A phone's toolbar has room for less: "Nov 16 – 22", "Nov 30 – Dec 6", or still "November 2026".
  def short_title
    return title if month?

    first, last = range.first, range.last
    "#{I18n.l(first, format: :short_month_day)} – #{(first.month == last.month ? last.day : I18n.l(last, format: :short_month_day))}"
  end

  def previous_date
    month? ? date.beginning_of_month.prev_month : first_day - 7
  end

  def next_date
    month? ? date.beginning_of_month.next_month : first_day + 7
  end

  private
    def first_day
      (month? ? date.beginning_of_month : date).beginning_of_week(:monday)
    end
end
