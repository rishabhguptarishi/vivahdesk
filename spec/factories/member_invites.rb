FactoryBot.define do
  factory :member_invite do
    wedding
    association :invited_by, factory: :user
    sequence(:email) { |n| "invitee#{n}@example.com" }
    role { "organizer" }
  end
end
