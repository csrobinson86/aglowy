# The week's program on wol.jw.org, by ISO week: week 27 of 2026 is 29 June–5 July. Meeting notes and parts link to it,
# and the AI purposes put it in their questions as text. Aglowy builds the address and never requests it
# (docs/design/listening-game.md, Traps 1).
MeetingProgram = Data.define(:week_of) do
  self::PROGRAM_URL = "https://wol.jw.org/en/wol/meetings/r1/lp-e"

  def url
    "#{self.class::PROGRAM_URL}/#{week_of.cwyear}/#{week_of.cweek}"
  end
end
