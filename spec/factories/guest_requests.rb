FactoryBot.define do
  factory :guest_request do
    wedding
    kind { "join" }
    sequence(:name) { |n| "Ravi Verma #{n}" }
    sequence(:phone) { |n| "+9198111#{(10000 + n).to_s.rjust(5, '0')}" }
  end
end
