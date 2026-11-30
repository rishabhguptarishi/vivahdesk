FactoryBot.define do
  factory :push_subscription do
    household
    sequence(:endpoint) { |n| "https://fcm.googleapis.com/fcm/send/device-#{n}" }
    p256dh { "p256dh-key" }
    auth { "auth-key" }
  end
end
