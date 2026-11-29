class EventRemindersJob < ApplicationJob
  queue_as :default

  def perform
    Reminders::Dispatch.call
  end
end
