FactoryBot.define do
  factory :household do
    wedding
    sequence(:name) { |n| "Sharma family #{n}" }
    side { "bride" }
    seats_allowed { 4 }
  end

  factory :guest do
    household
    sequence(:name) { |n| "Guest #{n}" }
    age_group { "adult" }
  end

  factory :event_invitation do
    household
    event { association :event, wedding: household.wedding }
  end

  factory :rsvp do
    guest
    event { association :event, wedding: guest.household.wedding }
  end
end
