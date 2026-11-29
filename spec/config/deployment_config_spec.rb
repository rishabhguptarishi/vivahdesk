require "rails_helper"

RSpec.describe "Deployment config" do
  it "schedules the nightly database backup in the production block" do
    recurring = YAML.safe_load(ERB.new(Rails.root.join("config/recurring.yml").read).result, aliases: true)
    task = recurring.fetch("production").values.find { |t| t["class"] == "DatabaseBackupJob" }

    expect(task).to be_present
    expect(task["schedule"]).to match(/every day at/)
  end

  it "defines an r2 Active Storage service from R2_* variables" do
    raw = Rails.root.join("config/storage.yml").read
    service = YAML.safe_load(ERB.new(raw).result, aliases: true).fetch("r2")

    expect(service["service"]).to eq("S3")
    expect(service["region"]).to eq("auto")
    expect(raw).to include("R2_ACCESS_KEY_ID", "R2_SECRET_ACCESS_KEY", "R2_BUCKET", "R2_ENDPOINT")
  end

  it "ships a Render blueprint with a free web service and database and no secret values" do
    blueprint = YAML.safe_load(Rails.root.join("render.yaml").read)
    web = blueprint["services"].first
    env = web["envVars"].index_by { |v| v["key"] }

    expect(web).to include("type" => "web", "runtime" => "docker", "plan" => "free")
    expect(blueprint["databases"].first["plan"]).to eq("free")
    expect(env["DEMO_MODE"]["value"]).to eq("true")
    expect(env["SOLID_QUEUE_IN_PUMA"]["value"]).to eq("true")
    expect(env["RAILS_MASTER_KEY"]).to include("sync" => false)
    expect(env["SECRET_KEY_BASE"]).to include("sync" => false)
    %w[ANTHROPIC_API_KEY VAPID_PUBLIC_KEY VAPID_PRIVATE_KEY VAPID_SUBJECT WHATSAPP_PROVIDER WHATSAPP_REMINDER_TEMPLATE].each do |key|
      expect(env[key]).to eq("key" => key, "sync" => false)
    end
    expect(env["DATABASE_URL"]["fromDatabase"]).to include("property" => "connectionString")
  end
end
