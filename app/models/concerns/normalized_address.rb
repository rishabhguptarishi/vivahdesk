# A street address for a wedding or an event (the two stay comparable). Each line
# loses stray whitespace (tabs, non-breaking spaces, doubled spaces) and blank lines
# go; the line breaks themselves stay, since the calendar file keeps them.
# A changed address typed without a Maps pick also drops the old place's id.
module NormalizedAddress
  extend ActiveSupport::Concern

  included do
    normalizes :address, with: ->(address) {
      address.to_s.split(/\r\n|\r|\n/).map { |line| line.gsub(/[[:space:]]+/, " ").strip }.compact_blank.join("\n").presence
    }
    before_validation :clear_stale_place_id
  end

  private

  def clear_stale_place_id
    self.place_id = nil if will_save_change_to_address? && !will_save_change_to_place_id?
  end
end
