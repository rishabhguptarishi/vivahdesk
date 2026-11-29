FactoryBot.define do
  factory :event_reminder do
    event
    household { association :household, wedding: event.wedding }
    channel { "push" }
    sent_at { Time.current }
  end
end
