require "test_helper"

# The week's program on wol.jw.org, by ISO week. Aglowy builds the address and never requests it
# (docs/design/listening-game.md, Traps 1).
class MeetingProgramTest < ActiveSupport::TestCase
  test "url is the ISO week's program: 29 June 2026 is week 27" do
    assert_equal "https://wol.jw.org/en/wol/meetings/r1/lp-e/2026/27", MeetingProgram.new(Date.new(2026, 6, 29)).url
  end

  test "url uses the ISO year for a week that starts in December" do
    assert MeetingProgram.new(Date.new(2026, 12, 28)).url.end_with?("/2026/53")
    assert MeetingProgram.new(Date.new(2024, 12, 30)).url.end_with?("/2025/1")
  end
end
