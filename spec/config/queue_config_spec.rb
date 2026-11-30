require "rails_helper"

RSpec.describe "config/queue.yml" do
  let(:workers) do
    YAML.safe_load(ERB.new(Rails.root.join("config/queue.yml").read).result, aliases: true).fetch("production").fetch("workers")
  end
  let(:polled) { workers.flat_map { |w| Array(w["queues"]).flat_map { |q| q.to_s.split(",").map(&:strip) } } }

  def polled?(queue) = polled.include?("*") || polled.include?(queue.to_s)

  it "polls every queue the app can enqueue to" do
    Rails.application.eager_load!
    recurring = YAML.safe_load(ERB.new(Rails.root.join("config/recurring.yml").read).result, aliases: true).fetch("production", {})
    queues = ApplicationJob.descendants.map { |job| job.new.queue_name }
    queues << SolidQueue::RecurringJob.queue_name
    queues += recurring.values.filter_map { |task| task["queue"] }
    queues += ActiveStorage.queues.values
    queues << ActionMailer::Base.deliver_later_queue_name

    unpolled = queues.compact.map(&:to_s).uniq.reject { |q| polled?(q) }
    expect(unpolled).to be_empty
  end

  it "includes the Solid Queue recurring-command queue explicitly" do
    expect(SolidQueue::RecurringJob.queue_name).to eq("solid_queue_recurring")
    expect(polled).to include("solid_queue_recurring")
  end

  it "gives Ask its own two-thread worker that no other worker shares" do
    ask, others = workers.partition { |w| Array(w["queues"]).map(&:to_s) == [ "ask" ] }
    expect(ask.sole["threads"]).to eq(2)
    expect(others.flat_map { |w| Array(w["queues"]).map(&:to_s) }).not_to include("ask", "*")
  end
end
