require "rails_helper"

RSpec.describe Planning::StarterList do
  let(:wedding) { create(:wedding, starts_on: Date.new(2027, 12, 12), ends_on: Date.new(2027, 12, 14)) }
  let(:today) { Date.new(2027, 1, 1) }

  it "adds every starter task once, with dates counted back from the wedding start" do
    added = described_class.call(wedding, today:, locale: :en)
    expect(added).to eq(described_class::TASKS.size)
    key, days, _side = described_class::TASKS.first
    expect(wedding.checklist_tasks.find_by(template_key: key).due_on).to eq(Date.new(2027, 12, 12) - days)
  end

  it "has about forty tasks with the named examples" do
    expect(described_class::TASKS.size).to be_between(38, 45)
    offsets = described_class::TASKS.to_h { |key, days, _| [ key, days ] }
    expect(offsets).to include("book_venue" => 270, "book_mehendi_artist" => 90, "confirm_pandit_muhurat" => 60, "final_headcount_caterer" => 7)
  end

  it "moves dates already past to today" do
    added = described_class.call(wedding, today: Date.new(2027, 12, 10), locale: :en)
    expect(added).to eq(described_class::TASKS.size)
    expect(wedding.checklist_tasks.find_by(template_key: "book_venue").due_on).to eq(Date.new(2027, 12, 10))
    expect(wedding.checklist_tasks.where("due_on < ?", Date.new(2027, 12, 10))).to be_empty
  end

  it "adds nothing the second time, even after a rename or tick" do
    described_class.call(wedding, today:, locale: :en)
    task = wedding.checklist_tasks.find_by(template_key: "book_venue")
    task.update!(title: "Renamed", done_at: Time.current)
    expect(described_class.call(wedding, today:, locale: :en)).to eq(0)
    expect(wedding.checklist_tasks.count).to eq(described_class::TASKS.size)
    expect(task.reload.title).to eq("Renamed")
  end

  it "brings back a deleted starter task" do
    described_class.call(wedding, today:, locale: :en)
    wedding.checklist_tasks.find_by(template_key: "book_venue").destroy!
    expect(described_class.call(wedding, today:, locale: :en)).to eq(1)
    expect(wedding.checklist_tasks.find_by(template_key: "book_venue")).to be_present
  end

  it "writes titles in the given locale" do
    described_class.call(wedding, today:, locale: :hi)
    key = described_class::TASKS.first.first
    expect(wedding.checklist_tasks.find_by(template_key: key).title).to eq(I18n.t("planning.starter_tasks.#{key}", locale: :hi))
  end

  it "has a title in English and Hindi for every key, within the length limit" do
    described_class::TASKS.each do |key, _days, _side|
      %i[en hi].each do |locale|
        title = I18n.t("planning.starter_tasks.#{key}", locale:, default: nil)
        expect(title).to be_present, "#{locale} #{key}"
        expect(title.length).to be <= 200
      end
    end
  end

  it "never duplicates under a race" do
    described_class.call(wedding, today:, locale: :en)
    # Every insert is "on conflict do nothing" against the unique index, so a
    # second click, or one at the same moment, adds nothing.
    expect(described_class.call(wedding, today:, locale: :en)).to eq(0)
    expect(wedding.checklist_tasks.count).to eq(described_class::TASKS.size)
    expect { ChecklistTask.insert!({ wedding_id: wedding.id, title: "x", template_key: "book_venue", side: "both" }) }
      .to raise_error(ActiveRecord::RecordNotUnique)
  end
end
