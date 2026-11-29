# Stores or removes the push subscription of the household that owns the link.
# Same lookup, headers and throttling as the guest page.
class Guest::PushSubscriptionsController < Guest::RsvpsController
  def create
    subscription = PushSubscription.find_or_initialize_by(endpoint: subscription_params[:endpoint].to_s)
    subscription.assign_attributes(household: @household, p256dh: keys[:p256dh], auth: keys[:auth], locale: I18n.locale.to_s)
    if subscription.save
      head :created
    else
      head :unprocessable_content
    end
  end

  def destroy
    @household.push_subscriptions.where(endpoint: params[:endpoint].to_s).delete_all
    head :no_content
  end

  private

  def subscription_params = params.permit(:endpoint, keys: %i[p256dh auth])

  def keys = subscription_params[:keys] || {}
end
