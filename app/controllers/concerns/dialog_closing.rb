# A dialog loaded into a page's Turbo Frame, closed after a save (docs/design/calendar.md, The household event dialog).
# The template empties the frame and either refreshes the page, whose refresh shows the notice, or redraws in place
# (redraw: true) with the notice now. A request the dialog didn't send goes to fallback with the notice.
module DialogClosing
  extend ActiveSupport::Concern

  private

  # The block sets up what the template needs, only when it's rendered.
  def close_dialog(fallback:, notice: nil, template: :saved, redraw: false)
    if dialog_request?
      (redraw ? flash.now : flash)[:notice] = notice if notice
      yield if block_given?
      render template, formats: :turbo_stream
    else
      redirect_to fallback, notice:, status: :see_other
    end
  end

  def dialog_request?
    request.format.turbo_stream?
  end
end
