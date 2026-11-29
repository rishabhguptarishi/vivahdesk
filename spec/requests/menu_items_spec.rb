require "rails_helper"

RSpec.describe "Menu items", type: :request do
  let(:wedding) { create(:wedding) }
  let(:user) { create(:user) }
  let(:event) { create(:event, wedding:) }

  def valid_params(overrides = {}) = { menu_item: { course: "starters", name: "Paneer tikka", diet: "veg" }.merge(overrides) }

  %w[owner organizer].each do |role|
    context "as #{role}" do
      before do
        create(:membership, user:, wedding:, role:)
        sign_in(user)
      end

      it "shows the menu section on the event edit page, grouped with labels" do
        create(:menu_item, event:, course: "desserts", name: "Gulab jamun", diet: "veg")
        create(:menu_item, event:, course: "starters", name: "Fish fry", diet: "non_veg")
        get edit_wedding_event_path(wedding, event)

        expect(response.body).to include("Menu", "Gulab jamun", "Fish fry", "Desserts", "Starters", "Non-vegetarian")
      end

      it "creates an item at the end of the event's menu" do
        expect { post wedding_event_menu_items_path(wedding, event), params: valid_params }
          .to change(event.menu_items, :count).by(1)
        expect(response).to redirect_to(edit_wedding_event_path(wedding, event))
        expect(event.menu_items.last).to have_attributes(name: "Paneer tikka", course: "starters", diet: "veg", position: 1)
      end

      it "re-renders the event page on invalid input" do
        expect { post wedding_event_menu_items_path(wedding, event), params: valid_params(name: "") }
          .not_to change(MenuItem, :count)
        expect(response).to have_http_status(:unprocessable_content)
        expect(response.body).to include("Edit event")
      end

      it "rejects an unknown course" do
        post wedding_event_menu_items_path(wedding, event), params: valid_params(course: "snacks")
        expect(response).to have_http_status(:unprocessable_content)
      end

      it "edits and updates an item" do
        item = create(:menu_item, event:)
        get edit_wedding_event_menu_item_path(wedding, event, item)
        expect(response).to have_http_status(:ok)
        patch wedding_event_menu_item_path(wedding, event, item), params: valid_params(name: "Dal", diet: "jain")
        expect(response).to redirect_to(edit_wedding_event_path(wedding, event))
        expect(item.reload).to have_attributes(name: "Dal", diet: "jain")
      end

      it "re-renders the edit page when the update is invalid" do
        item = create(:menu_item, event:)
        patch wedding_event_menu_item_path(wedding, event, item), params: valid_params(name: "")
        expect(response).to have_http_status(:unprocessable_content)
        expect(item.reload.name).not_to eq("")
      end

      it "destroys an item" do
        item = create(:menu_item, event:)
        expect { delete wedding_event_menu_item_path(wedding, event, item) }.to change(MenuItem, :count).by(-1)
        expect(response).to redirect_to(edit_wedding_event_path(wedding, event))
      end

      it "moves an item" do
        a = create(:menu_item, event:)
        b = create(:menu_item, event:)
        post move_wedding_event_menu_item_path(wedding, event, b), params: { position: 1 }
        expect(event.menu_items.reload.map(&:id)).to eq([ b.id, a.id ])
        expect(response).to redirect_to(edit_wedding_event_path(wedding, event))
      end

      it "404s for another wedding's event or an item of another event" do
        foreign_event = create(:event)
        foreign_item = create(:menu_item, event: foreign_event)
        own_other = create(:menu_item, event: create(:event, wedding:))

        post wedding_event_menu_items_path(wedding, foreign_event), params: valid_params
        expect(response).to have_http_status(:not_found)
        patch wedding_event_menu_item_path(wedding, event, foreign_item), params: valid_params
        expect(response).to have_http_status(:not_found)
        patch wedding_event_menu_item_path(wedding, event, own_other), params: valid_params
        expect(response).to have_http_status(:not_found)
        expect { delete wedding_event_menu_item_path(wedding, event, foreign_item) }.not_to change(MenuItem, :count)
        post move_wedding_event_menu_item_path(wedding, event, foreign_item), params: { position: 1 }
        expect(response).to have_http_status(:not_found)
        post wedding_event_menu_items_path(foreign_event.wedding, foreign_event), params: valid_params
        expect(response).to have_http_status(:not_found)
      end
    end
  end

  it "requires sign-in" do
    post wedding_event_menu_items_path(wedding, event), params: valid_params
    expect(response).to redirect_to(new_session_path)
    expect(MenuItem.count).to eq(0)
  end
end
