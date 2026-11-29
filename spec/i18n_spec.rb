require "rails_helper"
require "i18n/tasks"

RSpec.describe "I18n" do
  let(:i18n) { I18n::Tasks::BaseTask.new }
  let(:missing_keys) { i18n.missing_keys }
  let(:unused_keys) { i18n.unused_keys }

  it "has every English key translated into every other locale (and no orphans)" do
    expect(missing_keys).to be_empty,
      "Missing #{missing_keys.leaves.count} i18n keys, run `bundle exec i18n-tasks missing' to show them"
  end

  it "has no unused keys" do
    expect(unused_keys).to be_empty,
      "#{unused_keys.leaves.count} unused i18n keys, run `bundle exec i18n-tasks unused' to show them"
  end

  it "keeps the same interpolation variables in every locale" do
    expect(i18n.inconsistent_interpolations).to be_empty,
      "#{i18n.inconsistent_interpolations.leaves.count} i18n keys have inconsistent interpolations"
  end
end
