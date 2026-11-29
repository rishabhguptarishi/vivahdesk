module AsksHelper
  RECENT = 5

  # The asker's own last questions: an organizer's in this wedding, or this household's.
  def recent_ask_questions(user: nil, household: nil)
    scope = household ? AskQuestion.where(household:) : AskQuestion.where(wedding: Current.wedding, user:)
    scope.recent.limit(RECENT)
  end
end
