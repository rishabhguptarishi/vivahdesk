class WeddingsController < ApplicationController
  include WeddingScoped
  skip_before_action :set_wedding, except: :show

  def index
    @weddings = Current.user.weddings.kept.order(:starts_on)
  end

  def show
    @wedding = Current.wedding
  end

  def new
    @wedding = Wedding.new
  end

  def create
    @wedding = Wedding.new(wedding_params)
    saved = Wedding.transaction do
      @wedding.save && @wedding.memberships.create!(user: Current.user, role: "owner")
    end
    if saved
      redirect_to wedding_path(@wedding), notice: t(".created")
    else
      render :new, status: :unprocessable_content
    end
  end

  private

  def wedding_params
    params.expect(wedding: %i[title starts_on ends_on time_zone default_locale bride_side_label
                              groom_side_label rsvp_deadline_on cover_image])
  end
end
