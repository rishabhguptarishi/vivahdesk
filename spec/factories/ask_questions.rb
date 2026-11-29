FactoryBot.define do
  factory :ask_question do
    wedding
    sequence(:question) { |n| "Question #{n}?" }
    # Exactly one asker: a household when given, otherwise a user.
    user { household ? nil : association(:user) }
  end
end
