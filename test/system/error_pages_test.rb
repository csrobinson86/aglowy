require "application_system_test_case"

# The static error page a non-member lands on: a household from someone else's URL is a 404. The test environment shows
# Rails' debug page for a real missing record (consider_all_requests_local), so this visits the file itself.
class ErrorPagesTest < ApplicationSystemTestCase
  test "the 404 page is accessible" do
    visit "/404.html"

    assert_title "The page you were looking for doesn't exist (404 Not found)"
    assert_accessible
  end
end
