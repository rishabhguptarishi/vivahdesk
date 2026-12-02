# Google Maps links built from a stored address (and, when the organizer picked
# one from search, the place id). Nothing user-supplied becomes a raw URL.
module Maps
  BASE = "https://www.google.com/maps/search/?api=1".freeze

  def self.url(address:, place_id: nil)
    return if address.blank?

    link = "#{BASE}&query=#{ERB::Util.url_encode(address.strip)}"
    link += "&query_place_id=#{ERB::Util.url_encode(place_id)}" if place_id.present?
    link
  end
end
