FactoryBot.define do
  factory :payment do
    wedding
    label { "Advance" }
    category { "catering" }
    amount_rupees { 10_000 }
    due_on { Date.new(2027, 1, 15) }
  end
end
