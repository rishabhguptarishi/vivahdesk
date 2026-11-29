# VAPID identity for browser push. Reminders stay off until all three are set.
Rails.application.config.x.vapid = {
  public_key: ENV["VAPID_PUBLIC_KEY"],
  private_key: ENV["VAPID_PRIVATE_KEY"],
  subject: ENV["VAPID_SUBJECT"]
}
