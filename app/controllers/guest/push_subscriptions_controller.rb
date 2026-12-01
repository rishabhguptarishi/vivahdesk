# Stores or removes the push subscription of the logged-in guest session.
# Same session, headers and throttling as the family page.
class Guest::PushSubscriptionsController < Guest::RsvpsController
  def create
    attempts = 0
    begin
      subscription = PushSubscription.find_or_initialize_by(endpoint: subscription_params[:endpoint].to_s)
      subscription.assign_attributes(household: @household, guest_session: current_guest_session, p256dh: keys[:p256dh], auth: keys[:auth], locale: I18n.locale.to_s)
      head(subscription.save ? :created : :unprocessable_content)
    rescue ActiveRecord::RecordNotUnique
      # A concurrent request stored the same endpoint first; retry as an update.
      retry if (attempts += 1) < 2
      head :conflict
    end
  end

  def destroy
    current_guest_session.push_subscriptions.where(endpoint: params[:endpoint].to_s).delete_all
    head :no_content
  end

  private

  def subscription_params = params.permit(:endpoint, keys: %i[p256dh auth])

  def keys = subscription_params[:keys] || {}
end
