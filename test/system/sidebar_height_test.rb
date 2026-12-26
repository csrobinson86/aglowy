require "application_system_test_case"

# From md up the sidebar is one window tall and stays put while the page scrolls, and only its nav list scrolls, so
# the household switcher and the footer (Notifications, Settings, the person and Sign out) are always on screen
# (docs/design/app-shell.md, Sidebar).
class SidebarHeightTest < ApplicationSystemTestCase
  setup do
    sign_in identities(:head)
  end

  teardown do
    cdp("Emulation.clearDeviceMetricsOverride")
  end

  test "on a page taller than the window, the footer is on screen at the top and at the bottom of the page" do
    emulate_viewport(1280, 720, phone: false)
    visit household_root_url(household_id: households(:home))
    assert_turbo_idle
    assert page.evaluate_script("document.documentElement.scrollHeight > window.innerHeight"), "the page is taller than the window"

    assert_footer_on_screen

    page.execute_script("window.scrollTo(0, document.documentElement.scrollHeight)")
    assert page.evaluate_script("window.scrollY > 0"), "the page scrolled"
    assert_footer_on_screen
    assert on_screen?("aside nav[aria-label='Main'] a[aria-current='page']"), "the sidebar stays put while the page scrolls"
    capture_screens("sidebar-page-bottom", viewports: { desktop: [ 1280, 720 ] })
  end

  test "when the nav is taller than the window, it scrolls between the switcher and the footer" do
    emulate_viewport(1280, 560, phone: false)
    visit household_root_url(household_id: households(:home))
    assert_turbo_idle

    assert_footer_on_screen
    assert_selected_bar_not_clipped
    assert on_screen?("aside .Truncate-text", text: households(:home).name), "the household switcher is on screen"
    assert_not on_screen?("aside nav[aria-label='Main'] a[href$='/my_goals']"), "My goals starts below the fold of the nav"

    page.execute_script("document.querySelector(\"aside nav[aria-label='Main'] a[href$='/my_goals']\").scrollIntoView({ block: 'end' })")
    assert on_screen?("aside nav[aria-label='Main'] a[href$='/my_goals']"), "scrolling the nav reaches My goals"
    assert_footer_on_screen
    assert_equal 0, page.evaluate_script("window.scrollY"), "the nav scrolls, not the page"
    capture_screens("sidebar-short-window", viewports: { desktop: [ 1280, 560 ] })
  end

  private
    def assert_footer_on_screen
      assert on_screen?("aside nav[aria-label='Main settings'] a[href$='/notifications']"), "Notifications is on screen"
      assert on_screen?("aside nav[aria-label='Main settings'] a[href$='/settings']"), "Settings is on screen"
      assert on_screen?("aside button[type=submit]", text: "Sign out"), "Sign out is on screen"
    end

    # Primer draws the selected item's bar 8px left of the list, so the scrolling nav must start at least that far left.
    def assert_selected_bar_not_clipped
      gap = page.evaluate_script(<<~JS)
        document.querySelector("aside nav[aria-label='Main'] li:has(a[aria-current='page'])").getBoundingClientRect().left -
          document.querySelector("aside .app-shell__nav").getBoundingClientRect().left
      JS
      assert_operator gap, :>=, 8, "the selected item's bar is inside the scrolling nav"
    end

    # Vertically inside the window and not clipped by a scrolling ancestor: the element is the one drawn at its own centre.
    def on_screen?(selector, text: nil)
      element = find(selector, text:, visible: :all)
      element.evaluate_script(<<~JS)
        (() => {
          const rect = this.getBoundingClientRect()
          if (rect.top < 0 || rect.bottom > window.innerHeight) return false
          const hit = document.elementFromPoint(rect.left + rect.width / 2, rect.top + rect.height / 2)
          return this.contains(hit)
        })()
      JS
    end
end
