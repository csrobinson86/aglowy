require "test_helper"

# The Banners above the brief (docs/design/daily-brief.md, The brief, its states): an earlier day's brief, with when
# today's is ready or Prepare today's brief, and a newest writing that ended without a brief, with Try again. Tuesday
# 17 November 2026 in Hannah's zone; her plan is ready by 5:00 AM.
class DailyBriefs::StatusBannerComponentTest < ViewComponent::TestCase
  include ActiveSupport::Testing::TimeHelpers

  TODAY = Date.new(2026, 11, 17)

  setup do
    @user = users(:head)
    @user.update!(time_zone: "Central Time (US & Canada)")
    @home = households(:home)
    travel_to central(9)
    @plan = travel_to(central(9) - 3.days) { DailyBrief::Plan.start(@user, starter: "husband_and_father") }
  end

  test "an earlier day's brief before ready-by says when today's is ready, with no button" do
    travel_to central(4)
    render_banner yesterday

    assert_selector ".Banner", count: 1
    assert_selector ".Banner svg.octicon-clock"
    assert_selector ".Banner", text: "This is your brief from Monday. Today's brief is ready by #{@plan.ready_by}."
    assert_no_button
  end

  test "an earlier day's brief after ready-by has Prepare today's brief" do
    render_banner yesterday

    assert_selector ".Banner", text: "This is your brief from Monday. Today's hasn't been made yet."
    assert_selector "form[action='/#{@home.id}/daily_brief'][method=post] button", text: "Prepare today's brief"
  end

  test "failed, flagged and off topic each give the warning Banner with their message" do
    { "failed" => "Couldn't write today's brief with AI this time. Here are the parts from your plan.",
      "flagged" => "The AI couldn't write a brief from this plan. Here are the parts from your plan.",
      "off_topic" => "The AI couldn't write a brief from this plan. Here are the parts from your plan." }.each do |status, message|
      brief = today_brief
      daily_brief_writing(brief, status:)

      render_banner brief.reload

      assert_selector ".Banner.Banner--warning svg.octicon-info", count: 1
      assert_selector ".Banner--warning", text: message
      brief.destroy!
    end
  end

  test "stopped gives the default Banner" do
    brief = today_brief
    daily_brief_writing(brief, status: "stopped")

    render_banner brief.reload

    assert_selector ".Banner svg.octicon-info"
    assert_no_selector ".Banner--warning"
    assert_selector ".Banner", text: "Writing today's brief was stopped. Here are the parts from your plan."
  end

  test "Try again only on today's brief with writings left" do
    brief = today_brief
    daily_brief_writing(brief, status: "failed")

    render_banner brief.reload

    assert_selector "form[action='/#{@home.id}/daily_brief/writings'][method=post] button", text: "Try again"
  end

  # Off topic keeps its use, as a failed or flagged one doesn't, so three of them are the day's 3 (Trap 14).
  test "no Try again at the limit" do
    brief = today_brief
    3.times { |minutes| travel(minutes.minutes) { daily_brief_writing(brief, status: "off_topic") } }

    render_banner brief.reload

    assert_selector ".Banner--warning"
    assert_no_button "Try again"
  end

  test "an earlier day's brief whose last writing failed draws both Banners, with no Try again" do
    brief = yesterday
    daily_brief_writing(brief, status: "failed")

    render_banner brief.reload

    assert_selector ".Banner", count: 2
    assert_selector ".Banner svg.octicon-clock"
    assert_selector ".Banner--warning", text: "Couldn't write today's brief with AI this time."
    assert_no_button "Try again"
  end

  test "today's written brief renders nothing, nor one with a later failed attempt after a written one" do
    brief = today_brief
    daily_brief_writing(brief, status: "written", result: { "thread" => "A thread." })

    render_banner brief.reload
    assert_no_selector ".Banner"

    travel(1.minute) { daily_brief_writing(brief, status: "failed") }

    render_banner brief.reload
    assert_no_selector ".Banner"
  end

  test "today's brief with no writing, or one being written, renders nothing" do
    brief = today_brief

    render_banner brief
    assert_no_selector ".Banner"

    daily_brief_writing(brief)

    render_banner brief.reload
    assert_no_selector ".Banner"
  end

  private
    def render_banner(brief)
      render_inline DailyBriefs::StatusBannerComponent.new(brief:, plan: @plan, today: TODAY, household: @home)
    end

    def today_brief
      @plan.prepare_brief
    end

    def yesterday
      @plan.prepare_brief(on: TODAY - 1)
    end

    def central(hour)
      ActiveSupport::TimeZone["Central Time (US & Canada)"].local(2026, 11, 17, hour)
    end
end
