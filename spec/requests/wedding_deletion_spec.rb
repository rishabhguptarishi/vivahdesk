require "rails_helper"

RSpec.describe "Wedding deletion, restore and export", type: :request do
  include ActiveSupport::Testing::TimeHelpers
  include ActiveJob::TestHelper

  let(:owner) { create(:user) }
  let(:organizer) { create(:user) }
  let(:wedding) { create(:wedding, title: "Asha & Ravi Deletable") }
  let!(:household) { create(:household, wedding:) }
  let!(:login_guest) { create(:guest, household:, phone: "+919876543210") }

  before do
    create(:membership, user: owner, wedding:, role: "owner")
    create(:membership, user: organizer, wedding:, role: "organizer")
  end

  describe "DELETE /weddings/:id" do
    it "lets an owner soft-delete, hiding the wedding and its guest link at once" do
      guest_log_in(wedding, "9876543210")
      get guest_rsvp_path(invite_token: wedding.invite_token)
      expect(response).to have_http_status(:ok)

      sign_in(owner)

      delete wedding_path(wedding)
      expect(response).to redirect_to(weddings_path)
      expect(wedding.reload.discarded_at).to be_present

      get weddings_path
      expect(response.body).to include(I18n.t("weddings.index.recently_deleted"))
      get wedding_path(wedding)
      expect(response).to have_http_status(:not_found)
      get wedding_dashboard_path(wedding)
      expect(response).to have_http_status(:not_found)
      get guest_rsvp_path(invite_token: wedding.invite_token)
      expect(response).to have_http_status(:not_found)
    end

    it "refuses an organizer with 403 and keeps the wedding" do
      sign_in(organizer)
      delete wedding_path(wedding)
      expect(response).to have_http_status(:forbidden)
      expect(wedding.reload.discarded_at).to be_nil
    end

    it "returns 404 to a non-member trying to delete" do
      sign_in(create(:user))
      delete wedding_path(wedding)
      expect(response).to have_http_status(:not_found)
      expect(wedding.reload.discarded_at).to be_nil
    end

    it "drops the deleted wedding's title from the main list" do
      sign_in(owner)
      delete wedding_path(wedding)
      get weddings_path
      main_list = response.body.split(I18n.t("weddings.index.recently_deleted")).first
      expect(main_list).not_to include("Asha &amp; Ravi Deletable")
      expect(response.body).to include("Asha &amp; Ravi Deletable")
    end

    it "shows the recently deleted section to owners only" do
      wedding.soft_delete!
      sign_in(organizer)
      get weddings_path
      expect(response.body).not_to include("Asha &amp; Ravi Deletable")
      expect(response.body).not_to include(I18n.t("weddings.index.recently_deleted"))
    end

    it "shows the settings danger zone to owners and not organizers" do
      sign_in(owner)
      get edit_wedding_path(wedding)
      expect(response.body).to include(I18n.t("weddings.edit.danger.delete"), I18n.t("weddings.edit.danger.export"))
      delete session_path
      sign_in(organizer)
      get edit_wedding_path(wedding)
      expect(response.body).not_to include(I18n.t("weddings.edit.danger.delete"))
    end
  end

  describe "POST /weddings/:id/restore" do
    before { wedding.soft_delete! }

    it "restores on day 13" do
      sign_in(owner)
      travel_to(13.days.from_now) do
        post restore_wedding_path(wedding)
        expect(response).to redirect_to(wedding_path(wedding))
        expect(wedding.reload.discarded_at).to be_nil
      end
    end

    it "refuses on day 15" do
      sign_in(owner)
      travel_to(15.days.from_now) do
        post restore_wedding_path(wedding)
        expect(response).to redirect_to(weddings_path)
        expect(flash[:alert]).to eq(I18n.t("weddings.restore.expired"))
        expect(wedding.reload.discarded_at).to be_present
      end
    end

    it "agrees at exactly 14 days: not listed, not restorable, purgeable" do
      sign_in(owner)
      # travel_to drops sub-second precision, so pin the deletion to a whole second.
      wedding.update_columns(discarded_at: Time.current.change(usec: 0))
      travel_to(wedding.discarded_at + 14.days) do
        get weddings_path
        expect(response.body).not_to include(I18n.t("weddings.index.restore"))
        expect(Wedding.recently_deleted).not_to include(wedding)
        expect(Wedding.purgeable).to include(wedding)
        expect { wedding.restore! }.to raise_error(Wedding::RestoreExpired)
      end
      travel_to(wedding.discarded_at + 14.days - 1.second) do
        expect(Wedding.recently_deleted).to include(wedding)
        expect(Wedding.purgeable).not_to include(wedding)
        expect { wedding.restore! }.not_to raise_error
      end
    end

    it "is not available to organizers or strangers" do
      sign_in(organizer)
      post restore_wedding_path(wedding)
      expect(response).to have_http_status(:not_found)
      expect(wedding.reload.discarded_at).to be_present
    end
  end

  describe "exports" do
    it "enqueues the job for an owner and tells them an email is coming" do
      sign_in(owner)
      expect { post wedding_exports_path(wedding) }.to have_enqueued_job(ExportWeddingJob)
      expect(flash[:notice]).to eq(I18n.t("weddings.wedding_exports.create.queued"))
      expect(WeddingExport.last).to have_attributes(wedding:, requested_by: owner)
    end

    it "refuses an organizer and a non-member" do
      sign_in(organizer)
      expect { post wedding_exports_path(wedding) }.not_to have_enqueued_job(ExportWeddingJob)
      expect(response).to have_http_status(:forbidden)
      delete session_path
      sign_in(create(:user))
      post wedding_exports_path(wedding)
      expect(response).to have_http_status(:not_found)
    end

    it "lets an owner export a wedding during its 14 days in the bin" do
      wedding.soft_delete!
      sign_in(owner)
      expect { post wedding_exports_path(wedding) }.to have_enqueued_job(ExportWeddingJob)
    end

    context "with a built archive" do
      let(:export) { WeddingExport.create!(wedding:, requested_by: owner) }

      before do
        perform_enqueued_jobs { ExportWeddingJob.perform_later(export) }
      end

      it "downloads for an owner, over an authenticated route" do
        sign_in(owner)
        get download_wedding_export_path(wedding, export)
        expect(response).to have_http_status(:ok)
        expect(response.media_type).to eq("application/zip")
        expect(response.body.bytes.first(2)).to eq("PK".bytes)
      end

      it "requires sign in" do
        get download_wedding_export_path(wedding, export)
        expect(response).to redirect_to(new_session_path)
      end

      it "will not serve one wedding's export through another wedding's URL" do
        other = create(:wedding)
        create(:membership, user: owner, wedding: other, role: "owner")
        sign_in(owner)
        get download_wedding_export_path(other, export)
        expect(response).to have_http_status(:not_found)
      end

      it "is 403 for a non-owner member and 404 for a non-member" do
        sign_in(organizer)
        get download_wedding_export_path(wedding, export)
        expect(response).to have_http_status(:forbidden)
        delete session_path
        sign_in(create(:user))
        get download_wedding_export_path(wedding, export)
        expect(response).to have_http_status(:not_found)
      end

      it "is refused after it expires" do
        sign_in(owner)
        travel_to(25.hours.from_now) do
          get download_wedding_export_path(wedding, export)
          expect(response).to have_http_status(:gone)
        end
      end

      it "still downloads while the wedding is in the bin" do
        wedding.soft_delete!
        sign_in(owner)
        get download_wedding_export_path(wedding, export)
        expect(response).to have_http_status(:ok)
      end

      it "emails a link to the download route and no blob URL" do
        mail = ActionMailer::Base.deliveries.last
        expect(mail.to).to eq([ owner.email ])
        body = [ mail.text_part.body.to_s, mail.html_part.body.to_s ].join
        expect(body).to include("http://example.com#{download_wedding_export_path(wedding, export)}")
        expect(body).not_to match(%r{rails/active_storage|/blobs/})
      end
    end
  end
end
