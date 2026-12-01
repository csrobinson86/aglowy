# Finding a personal study's question on the page in a system test (docs/design/personal-study.md, The study page).
module StudyAnswerHelper
  private
    # A question's card, by its question: an earlier answer's "Keep digging" chip can have the same words.
    def question_card(prompt)
      find(".study-question") { it.has_selector?("p", exact_text: prompt, wait: false) }
    end
end
