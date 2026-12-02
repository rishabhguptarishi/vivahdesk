class WeddingsController < ApplicationController
  include WeddingScoped

  SETTINGS_FIELDS = %i[whatsapp_template].freeze

  skip_before_action :set_wedding, except: %i[show edit update destroy regenerate_invite]
  before_action :require_owner!, only: %i[destroy regenerate_invite]

  def index
    @weddings = Current.user.weddings.kept.order(:starts_on)
    @recently_deleted = owned_deleted_weddings.recently_deleted.order(discarded_at: :desc)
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

  def edit
    @wedding = Current.wedding
  end

  def update
    @wedding = Current.wedding
    if @wedding.update(wedding_params(*SETTINGS_FIELDS))
      redirect_to wedding_path(@wedding), notice: t(".updated")
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    Current.wedding.soft_delete!
    redirect_to weddings_path, notice: t(".deleted", days: Wedding::RESTORE_WINDOW.in_days.to_i)
  end

  # The old invite link stops working; guests who are logged in stay logged in.
  def regenerate_invite
    Current.wedding.regenerate_invite_token!
    redirect_to wedding_path(Current.wedding), notice: t(".regenerated")
  end

  # Looked up through the user's owner memberships: set_wedding only sees kept weddings.
  def restore
    wedding = owned_deleted_weddings.find(params[:id])
    wedding.restore!
    redirect_to wedding_path(wedding), notice: t(".restored")
  rescue Wedding::RestoreExpired
    redirect_to weddings_path, alert: t("weddings.restore.expired")
  end

  private

  def owned_deleted_weddings
    Wedding.where.not(discarded_at: nil).where(id: Current.user.memberships.where(role: "owner").select(:wedding_id))
  end

  # The create form's fields; the edit form adds the settings below.
  def wedding_params(*extra)
    params.expect(wedding: %i[title starts_on ends_on time_zone default_locale bride_side_label
                              groom_side_label rsvp_deadline_on cover_image address place_id] + extra)
  end
end
