class Weddings::MenuItemsController < ApplicationController
  include WeddingScoped
  before_action :set_event
  before_action :set_menu_item, only: %i[edit update destroy move]

  def create
    @menu_item = @event.menu_items.build(menu_item_params)
    if @menu_item.save
      redirect_to edit_wedding_event_path(Current.wedding, @event), notice: t(".created")
    else
      render "weddings/events/edit", status: :unprocessable_content
    end
  end

  def edit; end

  def update
    if @menu_item.update(menu_item_params)
      redirect_to edit_wedding_event_path(Current.wedding, @event), notice: t(".updated")
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    @menu_item.destroy!
    redirect_to edit_wedding_event_path(Current.wedding, @event), notice: t(".destroyed")
  end

  def move
    @menu_item.move_to(params[:position].to_i)
    redirect_to edit_wedding_event_path(Current.wedding, @event), notice: t(".moved")
  end

  private

  def set_event
    @event = Current.wedding.events.find(params[:event_id])
  end

  def set_menu_item
    @menu_item = @event.menu_items.find(params[:id])
  end

  def menu_item_params
    params.expect(menu_item: %i[course name diet])
  end
end
