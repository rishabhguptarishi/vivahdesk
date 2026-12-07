require "rails_helper"

RSpec.describe "Checklist", type: :request do
  let(:wedding) { create(:wedding) }
  let(:user) { create(:user) }

  def titles
    Nokogiri::HTML(response.body).css("[data-task]").map { |n| n["data-task"] }
  end

  %w[owner organizer bride groom].each do |role|
    context "as #{role}" do
      let!(:membership) { create(:membership, user: user, wedding: wedding, role: role) }

      before { sign_in(user) }

      it "creates a task assigned to a team member, ignoring the typed name" do
        post wedding_checklist_tasks_path(wedding), params: { checklist_task: { title: "Call pandit", membership_id: membership.id, assignee_name: "Ignored", side: "bride", due_on: "2027-01-05" } }
        expect(response).to redirect_to(wedding_checklist_tasks_path(wedding))
        expect(wedding.checklist_tasks.last).to have_attributes(membership: membership, assignee_name: user.name, side: "bride")
      end

      it "unassigns a member-assigned task when no member and no name is given on edit" do
        task = create(:checklist_task, wedding: wedding)
        task.assign(membership, nil)
        task.save!
        get edit_wedding_checklist_task_path(wedding, task)
        doc = Nokogiri::HTML(response.body)
        expect(doc.at_css("select[name='checklist_task[membership_id]'] option[selected]")["value"]).to eq(membership.id.to_s)
        expect(doc.at_css("input[name='checklist_task[assignee_name]']")["value"]).to be_nil
        patch wedding_checklist_task_path(wedding, task), params: { checklist_task: { title: task.title, membership_id: "", assignee_name: "" } }
        expect(task.reload).to have_attributes(membership: nil, assignee_name: nil)
      end

      it "pre-fills the typed name only for a task with no member" do
        task = create(:checklist_task, wedding: wedding, assignee_name: "Uncle Raj")
        get edit_wedding_checklist_task_path(wedding, task)
        expect(Nokogiri::HTML(response.body).at_css("input[name='checklist_task[assignee_name]']")["value"]).to eq("Uncle Raj")
        patch wedding_checklist_task_path(wedding, task), params: { checklist_task: { membership_id: "", assignee_name: "Uncle Raj" } }
        expect(task.reload.assignee_name).to eq("Uncle Raj")
        patch wedding_checklist_task_path(wedding, task), params: { checklist_task: { membership_id: membership.id, assignee_name: "" } }
        expect(task.reload).to have_attributes(membership: membership, assignee_name: user.name)
      end

      it "creates a task assigned to a typed name" do
        post wedding_checklist_tasks_path(wedding), params: { checklist_task: { title: "Book band", membership_id: "", assignee_name: " Uncle Raj " } }
        expect(wedding.checklist_tasks.last).to have_attributes(membership: nil, assignee_name: "Uncle Raj")
      end

      it "offers the team in the form and rejects another wedding's member, vendor and event" do
        get new_wedding_checklist_task_path(wedding)
        expect(Nokogiri::HTML(response.body).css("select[name='checklist_task[membership_id]'] option").map(&:text)).to include(user.name)
        other = create(:wedding)
        stranger = create(:membership, wedding: other, user: create(:user), role: "owner")
        post wedding_checklist_tasks_path(wedding), params: { checklist_task: { title: "X", membership_id: stranger.id } }
        expect(wedding.checklist_tasks.last.membership).to be_nil
        foreign = create(:vendor, wedding: other)
        post wedding_checklist_tasks_path(wedding), params: { checklist_task: { title: "Y", vendor_id: foreign.id } }
        expect(response).to have_http_status(:not_found)
        post wedding_checklist_tasks_path(wedding), params: { checklist_task: { title: "Z", event_id: create(:event, wedding: other).id } }
        expect(wedding.checklist_tasks.find_by(title: "Z").event).to be_nil
      end

      it "re-renders on invalid input" do
        post wedding_checklist_tasks_path(wedding), params: { checklist_task: { title: "" } }
        expect(response).to have_http_status(:unprocessable_content)
      end

      it "edits and deletes a task, with links on every row" do
        task = create(:checklist_task, wedding: wedding)
        get wedding_checklist_tasks_path(wedding)
        doc = Nokogiri::HTML(response.body)
        expect(doc.at_css("a[href='#{edit_wedding_checklist_task_path(wedding, task)}']")).to be_present
        expect(doc.at_css("form[action='#{wedding_checklist_task_path(wedding, task)}'] input[name='_method'][value='delete']")).to be_present
        get edit_wedding_checklist_task_path(wedding, task)
        expect(response).to have_http_status(:ok)
        patch wedding_checklist_task_path(wedding, task), params: { checklist_task: { title: "Renamed", assignee_name: "Bhai" } }
        expect(task.reload).to have_attributes(title: "Renamed", assignee_name: "Bhai")
        expect { delete wedding_checklist_task_path(wedding, task) }.to change(wedding.checklist_tasks, :count).by(-1)
        expect(response).to redirect_to(wedding_checklist_tasks_path(wedding))
      end

      it "filters: open by default, mine, done, overdue and side" do
        today = Time.current.in_time_zone(wedding.time_zone).to_date
        open_task = create(:checklist_task, wedding: wedding, title: "Open one")
        mine = create(:checklist_task, wedding: wedding, title: "Mine one", membership: membership)
        late = create(:checklist_task, wedding: wedding, title: "Late one", due_on: today - 2)
        future = create(:checklist_task, wedding: wedding, title: "Future one", due_on: today + 2)
        finished = create(:checklist_task, wedding: wedding, title: "Finished one", due_on: today - 5, done_at: Time.current)
        bride = create(:checklist_task, wedding: wedding, title: "Bride one", side: "bride")

        get wedding_checklist_tasks_path(wedding)
        expect(titles).to contain_exactly("Open one", "Mine one", "Late one", "Future one", "Bride one")
        get wedding_checklist_tasks_path(wedding, filter: "mine")
        expect(titles).to eq([ "Mine one" ])
        get wedding_checklist_tasks_path(wedding, filter: "done")
        expect(titles).to eq([ "Finished one" ])
        get wedding_checklist_tasks_path(wedding, filter: "overdue")
        expect(titles).to eq([ "Late one" ])
        expect(Nokogiri::HTML(response.body).css("[data-task='Late one'] .badge-overdue")).to be_present
        get wedding_checklist_tasks_path(wedding, side: "bride")
        expect(titles).to eq([ "Bride one" ])
        get wedding_checklist_tasks_path(wedding, side: "bride", filter: "bogus")
        expect(titles).to eq([ "Bride one" ])
        [ open_task, mine, late, future, finished, bride ]
      end

      it "keeps the filter when switching side" do
        get wedding_checklist_tasks_path(wedding, filter: "done")
        hrefs = Nokogiri::HTML(response.body).css("nav a").map { |a| a["href"] }
        expect(hrefs).to include("#{wedding_checklist_tasks_path(wedding)}?filter=done&side=bride")
      end

      it "toggles done and reopens, keeping filter and side" do
        task = create(:checklist_task, wedding: wedding)
        post toggle_wedding_checklist_task_path(wedding, task, filter: "mine", side: "bride")
        expect(response).to redirect_to(wedding_checklist_tasks_path(wedding, filter: "mine", side: "bride"))
        expect(task.reload).to have_attributes(done?: true, done_by: user)
        post toggle_wedding_checklist_task_path(wedding, task)
        expect(response).to redirect_to(wedding_checklist_tasks_path(wedding))
        expect(task.reload.done?).to be(false)
      end

      it "adds the starter list once and flashes how many were added" do
        post starter_wedding_checklist_tasks_path(wedding)
        added = wedding.checklist_tasks.count
        expect(added).to eq(Planning::StarterList::TASKS.size)
        expect(flash[:notice]).to eq(I18n.t("weddings.checklist_tasks.starter.added", count: added))
        post starter_wedding_checklist_tasks_path(wedding)
        expect(wedding.checklist_tasks.count).to eq(added)
        expect(flash[:notice]).to eq(I18n.t("weddings.checklist_tasks.starter.none"))
      end

      it "writes starter titles in the clicker's locale" do
        user.update!(locale: "hi")
        post starter_wedding_checklist_tasks_path(wedding)
        expect(wedding.checklist_tasks.pluck(:title)).to include(I18n.t("planning.starter_tasks.set_budget", locale: :hi))
      end

      it "404s for another wedding's task" do
        task = create(:checklist_task, wedding: create(:wedding))
        get edit_wedding_checklist_task_path(wedding, task)
        expect(response).to have_http_status(:not_found)
        post toggle_wedding_checklist_task_path(wedding, task)
        expect(response).to have_http_status(:not_found)
        delete wedding_checklist_task_path(wedding, task)
        expect(response).to have_http_status(:not_found)
      end
    end
  end
end
