module Planning
  # The standard Indian wedding checklist, dated back from the wedding's start.
  class StarterList
    # [key, days before the wedding starts, side]. Titles: planning.starter_tasks.<key>.
    TASKS = [
      [ "set_budget", 300, "both" ],
      [ "draft_guest_list", 290, "both" ],
      [ "choose_dates_with_pandit", 285, "both" ],
      [ "book_venue", 270, "both" ],
      [ "book_photographer", 240, "both" ],
      [ "book_caterer", 225, "both" ],
      [ "book_decorator", 210, "both" ],
      [ "book_travel_for_family", 200, "both" ],
      [ "book_stay_for_guests", 190, "both" ],
      [ "shop_bridal_outfit", 180, "bride" ],
      [ "shop_groom_outfit", 180, "groom" ],
      [ "shop_jewellery", 170, "both" ],
      [ "book_makeup_artist", 150, "bride" ],
      [ "book_music_dj", 140, "both" ],
      [ "plan_sangeet_performances", 130, "both" ],
      [ "design_invitation", 120, "both" ],
      [ "book_baraat_band_and_horse", 110, "groom" ],
      [ "send_save_the_dates", 105, "both" ],
      [ "book_mehendi_artist", 90, "bride" ],
      [ "print_and_send_invitations", 90, "both" ],
      [ "plan_return_gifts", 80, "both" ],
      [ "order_wedding_cards_for_relatives", 75, "both" ],
      [ "finalise_menu_with_caterer", 70, "both" ],
      [ "confirm_pandit_muhurat", 60, "both" ],
      [ "list_puja_samagri", 55, "both" ],
      [ "bridal_outfit_fittings", 45, "bride" ],
      [ "groom_outfit_fittings", 45, "groom" ],
      [ "makeup_trial", 40, "bride" ],
      [ "track_rsvps", 30, "both" ],
      [ "plan_seating_and_rooms", 25, "both" ],
      [ "pack_for_wedding", 21, "both" ],
      [ "confirm_all_vendors", 14, "both" ],
      [ "pay_vendor_advances", 14, "both" ],
      [ "assign_family_duties", 12, "both" ],
      [ "final_headcount_caterer", 7, "both" ],
      [ "arrange_cash_envelopes", 7, "both" ],
      [ "pack_emergency_kit", 5, "both" ],
      [ "rehearse_ceremony_timings", 3, "both" ],
      [ "settle_final_payments", 2, "both" ],
      [ "hand_over_wedding_day_schedule", 1, "both" ]
    ].freeze

    def self.call(wedding, today:, locale:)
      new(wedding, today:, locale:).call
    end

    def initialize(wedding, today:, locale:)
      @wedding = wedding
      @today = today
      @locale = locale
    end

    # Returns how many tasks were added. The partial unique index makes every
    # insert "on conflict do nothing", so repeats and races add nothing twice.
    def call
      now = Time.current
      rows = TASKS.map do |key, days, side|
        { wedding_id: @wedding.id, template_key: key, side:, created_at: now, updated_at: now,
          title: I18n.t("planning.starter_tasks.#{key}", locale: @locale),
          due_on: [ @wedding.starts_on - days, @today ].max }
      end
      ChecklistTask.insert_all(rows, unique_by: :index_checklist_tasks_on_wedding_id_and_template_key).length
    end
  end
end
