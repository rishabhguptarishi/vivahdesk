require "rails_helper"

RSpec.describe ChecklistTask do
  it "copies a team member's name when assigned" do
    task = create(:checklist_task)
    membership = create(:membership, wedding: task.wedding)
    task.assign(membership, "ignored")
    expect(task.membership).to eq(membership)
    expect(task.assignee_name).to eq(membership.user.name)
  end

  it "takes a typed name when there is no member" do
    task = build(:checklist_task)
    task.assign(nil, "Mama ji")
    expect(task.membership).to be_nil
    expect(task.assignee_name).to eq("Mama ji")
  end

  it "keeps the name and drops the link when the member is removed" do
    task = create(:checklist_task)
    membership = create(:membership, wedding: task.wedding)
    task.assign(membership, nil)
    task.save!
    membership.destroy!
    expect(task.reload.membership_id).to be_nil
    expect(task.assignee_name).to eq(membership.user.name)
  end

  it "toggles done and back, recording who" do
    task = create(:checklist_task)
    user = create(:user)
    task.toggle!(by: user)
    expect(task).to be_done
    expect(task.done_by).to eq(user)
    expect(task.done_at).to be_present
    task.toggle!(by: user)
    expect(task.reload).not_to be_done
    expect(task.done_by).to be_nil
  end

  it "orders open tasks by due date with undated last" do
    wedding = create(:wedding)
    late = create(:checklist_task, wedding:, due_on: Date.new(2027, 3, 1))
    undated = create(:checklist_task, wedding:, due_on: nil)
    early = create(:checklist_task, wedding:, due_on: Date.new(2027, 1, 1))
    create(:checklist_task, wedding:, done_at: Time.current)
    expect(wedding.checklist_tasks.open.ordered).to eq([ early, late, undated ])
    expect(wedding.checklist_tasks.done.count).to eq(1)
  end

  it "is overdue only when open and past due" do
    today = Date.new(2027, 1, 10)
    expect(build(:checklist_task, due_on: today - 1).overdue?(today)).to be(true)
    expect(build(:checklist_task, due_on: today).overdue?(today)).to be(false)
    expect(build(:checklist_task, due_on: nil).overdue?(today)).to be(false)
    expect(build(:checklist_task, due_on: today - 1, done_at: Time.current).overdue?(today)).to be(false)
  end

  it "validates title, side and length limits" do
    expect(build(:checklist_task, title: "")).not_to be_valid
    expect(build(:checklist_task, title: "a" * 201)).not_to be_valid
    expect(build(:checklist_task, assignee_name: "a" * 101)).not_to be_valid
    expect(build(:checklist_task, side: "x")).not_to be_valid
    expect(create(:checklist_task).side).to eq("both")
  end

  it "rejects an event, vendor or membership from another wedding" do
    other = create(:wedding)
    expect(build(:checklist_task, event: create(:event, wedding: other))).not_to be_valid
    expect(build(:checklist_task, vendor: create(:vendor, wedding: other))).not_to be_valid
    expect(build(:checklist_task, membership: create(:membership, wedding: other))).not_to be_valid
  end
end
