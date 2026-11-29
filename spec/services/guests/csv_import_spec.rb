require "rails_helper"

RSpec.describe Guests::CsvImport do
  let(:wedding) { create(:wedding) }
  let!(:mehendi) { create(:event, wedding: wedding, name: "Mehendi") }
  let!(:sangeet) { create(:event, wedding: wedding, name: "Sangeet") }
  let(:header) { "household,guest,side,phone,age_group,meal,events\n" }

  def import(csv) = described_class.new(wedding, csv)

  it "previews a valid file as households with their guests and no errors" do
    result = import(header + <<~CSV).preview
      Sharma family,Raj Sharma,bride,+919876543210,adult,veg,
      sharma family,Sita Sharma,,,child,,
      Verma,Amit Verma,groom,,,jain,Mehendi
    CSV

    expect(result.errors).to be_empty
    expect(result.rows.map(&:name)).to eq([ "Sharma family", "Verma" ])
    sharma, verma = result.rows
    expect(sharma.side).to eq("bride")
    expect(sharma.phone).to eq("+919876543210")
    expect(sharma.guests.map(&:name)).to eq([ "Raj Sharma", "Sita Sharma" ])
    expect(sharma.guests.map(&:age_group)).to eq(%w[adult child])
    expect(sharma.guests.map(&:meal_preference)).to eq([ "veg", nil ])
    expect(sharma.events).to eq([ mehendi, sangeet ])
    expect(verma.events).to eq([ mehendi ])
  end

  it "commits households, guests, invitations and pending rsvp rows" do
    count = import(header + "Sharma,Raj,bride,,,,\nSharma,Sita,,,,,\nVerma,Amit,groom,,,,Sangeet\n").commit

    expect(count).to eq(2)
    sharma = wedding.households.find_by!(name: "Sharma")
    expect(sharma.seats_allowed).to eq(2)
    expect(sharma.events).to match_array([ mehendi, sangeet ])
    expect(Rsvp.where(guest: sharma.guests).count).to eq(4)
    expect(wedding.households.find_by!(name: "Verma").events).to eq([ sangeet ])
  end

  it "reports an unknown side with its line number and commits nothing" do
    importer = import(header + "Sharma,Raj,bride,,,,\nVerma,Amit,left,,,,\n")

    expect(importer.preview.errors.map(&:line)).to eq([ 3 ])
    expect(importer.preview.errors.first.message).to include("left")
    expect { expect(importer.commit).to eq(0) }.not_to change(Household, :count)
  end

  it "reports unknown age_group, meal and missing household or guest by line" do
    result = import(header + "A,One,,,teen,,\nB,Two,,,,fish,\n,Three,,,,,\nC,,,,,,\n").preview
    expect(result.errors.map(&:line)).to eq([ 2, 3, 4, 5 ])
  end

  it "reports an events cell naming an unknown event with the line number" do
    result = import(header + "Sharma,Raj,,,,,Mehendi;Wedding\n").preview
    expect(result.errors.map(&:line)).to eq([ 2 ])
    expect(result.errors.first.message).to include("Wedding")
  end

  it "matches event names case-insensitively" do
    result = import(header + "Sharma,Raj,,,,,mehendi ; SANGEET\n").preview
    expect(result.errors).to be_empty
    expect(result.rows.first.events).to eq([ mehendi, sangeet ])
  end

  it "rejects a household name that already exists in the wedding and creates nothing" do
    create(:household, wedding: wedding, name: "Sharma family")
    importer = import(header + "sharma family,Raj,,,,,\nVerma,Amit,,,,,\n")

    expect(importer.preview.errors.map(&:line)).to eq([ 2 ])
    expect { expect(importer.commit).to eq(0) }.not_to change(Household, :count)
    expect(Guest.count).to eq(0)
  end

  it "only checks names against its own wedding" do
    create(:household, wedding: create(:wedding), name: "Verma")
    expect(import(header + "Verma,Amit,,,,,\n").commit).to eq(1)
  end

  it "reads a UTF-8 byte-order mark" do
    csv = "﻿" + header + "शर्मा परिवार,राज,bride,,,,\n"
    result = import(csv).preview
    expect(result.errors).to be_empty
    expect(result.rows.first.name).to eq("शर्मा परिवार")
  end

  it "transcodes a Windows-1252 file" do
    csv = (header + "Müller family,José,both,,,,\n").encode("Windows-1252").b
    result = import(csv).preview
    expect(result.errors).to be_empty
    expect(result.rows.first.name).to eq("Müller family")
    expect(result.rows.first.guests.first.name).to eq("José")
  end

  it "accepts an IO and normalises headers" do
    io = StringIO.new(" Household , GUEST \nSharma,Raj\n")
    expect(described_class.new(wedding, io).preview.rows.size).to eq(1)
  end

  it "errors when required columns are missing" do
    result = import("name,person\nSharma,Raj\n").preview
    expect(result.errors.map(&:line)).to eq([ 1 ])
    expect(result.rows).to be_empty
  end

  it "rejects a file over 1 MB" do
    result = import(header + ("x" * (1.megabyte + 1))).preview
    expect(result.errors.size).to eq(1)
    expect(result.rows).to be_empty
  end

  it "rejects more than 2000 data rows" do
    rows = Array.new(2001) { |i| "H#{i},G#{i},,,,," }.join("\n")
    importer = import(header + rows + "\n")
    expect(importer.preview.errors.size).to eq(1)
    expect(importer.commit).to eq(0)
  end

  it "accepts exactly 2000 rows" do
    rows = Array.new(2000) { |i| "H#{i},G#{i},,,,," }.join("\n")
    expect(import(header + rows + "\n").preview.errors).to be_empty
  end

  it "reports a malformed CSV instead of raising" do
    expect(import(header + "\"Sharma,Raj\n").preview.errors).not_to be_empty
  end

  it "undoes the formula-injection guard that the export adds" do
    result = import(header + "Sharma,Raj,,'+919876543210,,,\n").preview
    expect(result.rows.first.phone).to eq("+919876543210")
  end

  it "normalizes valid phone numbers to E.164" do
    result = import(header + "Sharma,Raj,,98765 43210,,,\n").preview
    expect(result.rows.first.phone).to eq("+919876543210")
  end

  it "reports an invalid phone as a line error" do
    result = import(header + "Sharma,Raj,,12,,,\n").preview
    expect(result.errors.map(&:line)).to eq([ 2 ])
    expect(result.errors.first.message).to include("12", "not a valid phone number")
    expect(result.rows).to be_empty
  end

  describe "rows of one household" do
    it "errors when a later row names different events than the first" do
      result = import(header + "Sharma,Raj,,,,,Mehendi\nSharma,Sita,,,,,Sangeet\n").preview
      expect(result.errors.map(&:line)).to eq([ 3 ])
    end

    it "errors when the first row means all events and a later row names one" do
      result = import(header + "Sharma,Raj,,,,,\nSharma,Sita,,,,,Sangeet\n").preview
      expect(result.errors.map(&:line)).to eq([ 3 ])
    end

    it "lets later rows inherit or repeat the events" do
      result = import(header + "Sharma,Raj,,,,,Mehendi\nSharma,Sita,,,,,\nSharma,Om,,,,,mehendi\n").preview
      expect(result.errors).to be_empty
      expect(result.rows.first.events).to eq([ mehendi ])
    end

    it "errors on a conflicting side, case-insensitively otherwise equal" do
      expect(import(header + "Sharma,Raj,bride,,,,\nSharma,Sita,groom,,,,\n").preview.errors.map(&:line)).to eq([ 3 ])
      expect(import(header + "Sharma,Raj,bride,,,,\nSharma,Sita,BRIDE,,,,\n").preview.errors).to be_empty
    end

    it "errors on a conflicting phone but ignores spaces and dashes" do
      expect(import(header + "Sharma,Raj,,98765 43210,,,\nSharma,Sita,,9123456789,,,\n").preview.errors.map(&:line)).to eq([ 3 ])
      expect(import(header + "Sharma,Raj,,+91 98765-43210,,,\nSharma,Sita,,+919876543210,,,\n").preview.errors).to be_empty
    end

    it "uses a side and phone given only on a later row" do
      result = import(header + "Sharma,Raj,,,,,\nSharma,Sita,groom,9876543210,,,\n").preview
      expect(result.errors).to be_empty
      expect(result.rows.first.side).to eq("groom")
      expect(result.rows.first.phone).to eq("+919876543210")
    end
  end

  it "builds a template listing the wedding's events" do
    template = described_class.template(wedding)
    expect(template.lines.first.strip).to eq("household,guest,side,phone,age_group,meal,events")
    expect(template).to include("Mehendi;Sangeet")
  end
end
