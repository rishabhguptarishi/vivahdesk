module AsksHelper
  RECENT = 5

  # The asker's own last questions: an organizer's in this wedding, or this household's.
  def recent_ask_questions(user: nil, household: nil)
    scope = household ? AskQuestion.where(household:) : AskQuestion.where(wedding: Current.wedding, user:)
    scope.recent.limit(RECENT).to_a.each(&:expire_if_stale!)
  end

  # Where a pending question's element asks whether it has been answered yet.
  def ask_poll_path(ask_question)
    if ask_question.household
      guest_ask_path(invite_token: ask_question.household.wedding.invite_token, id: ask_question.id)
    else
      wedding_ask_path(ask_question.wedding_id, ask_question)
    end
  end
end
