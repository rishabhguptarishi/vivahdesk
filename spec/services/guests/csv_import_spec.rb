require "rails_helper"

RSpec.describe Guests::CsvImport do
  let(:wedding) { create(:wedding) }
  let(:header) { "household,guest,relation,side,phone,age_group\n" }

  def import(csv) = described_class.new(wedding, csv)

  it "previews a valid file as households with their members and no errors" do
    result = import(header + <<~CSV).preview
      Sharma family,Raj Sharma,Father,bride,+919876543210,adult
      sharma family,Sita Sharma,Mother,,,child
      Verma,Amit Verma,,groom,,
    CSV

    expect(result.errors).to be_empty
    expect(result.rows.map(&:name)).to eq([ "Sharma family", "Verma" ])
    sharma, verma = result.rows
    expect(sharma.side).to eq("bride")
    expect(sharma.phone).to eq("+919876543210")
    expect(sharma.guests.map(&:name)).to eq([ "Raj Sharma", "Sita Sharma" ])
    expect(sharma.guests.map(&:relation)).to eq(%w[Father Mother])
    expect(sharma.guests.map(&:age_group)).to eq(%w[adult child])
    expect(verma.guests.map(&:relation)).to eq([ nil ])
  end

  it "commits pending households with organizer-added members, the first row being the main contact" do
    count = import(header + "Sharma,Raj,Father,bride,,\nSharma,Sita,,,,child\nVerma,Amit,,groom,,\n").commit

    expect(count).to eq(2)
    sharma = wedding.households.find_by!(name: "Sharma")
    expect(sharma.response).to eq("pending")
    expect(sharma.guests.order(:id).pluck(:name, :relation, :age_group, :main_contact, :added_by_guest))
      .to eq([ [ "Raj", "Father", "adult", true, false ], [ "Sita", nil, "child", false, false ] ])
    expect(sharma.guests.map(&:reviewed?)).to eq([ true, true ])
  end

  it "ignores the events and meal columns of the old format and any other unknown column" do
    result = import("household,guest,side,phone,age_group,meal,events,colour\nSharma,Raj,bride,,adult,fish,Wedding,red\n").preview
    expect(result.errors).to be_empty
    expect(result.rows.first.guests.map(&:name)).to eq([ "Raj" ])
  end

  it "reports an unknown side with its line number and commits nothing" do
    importer = import(header + "Sharma,Raj,,bride,,\nVerma,Amit,,left,,\n")

    expect(importer.preview.errors.map(&:line)).to eq([ 3 ])
    expect(importer.preview.errors.first.message).to include("left")
    expect { expect(importer.commit).to eq(0) }.not_to change(Household, :count)
  end

  it "reports unknown age_group, missing household or guest and over-long names by line" do
    result = import(header + "A,One,,,,teen\n,Three,,,,\nC,,,,,\nD,#{"x" * 101},,,,\nE,Five,#{"r" * 51},,,\n").preview
    expect(result.errors.map(&:line)).to eq([ 2, 3, 4, 5, 6 ])
  end

  it "rejects a household name that already exists in the wedding and creates nothing" do
    create(:household, wedding: wedding, name: "Sharma family")
    importer = import(header + "sharma family,Raj,,,,\nVerma,Amit,,,,\n")

    expect(importer.preview.errors.map(&:line)).to eq([ 2 ])
    expect { expect(importer.commit).to eq(0) }.not_to change(Household, :count)
    expect(Guest.count).to eq(0)
  end

  it "only checks names against its own wedding" do
    create(:household, wedding: create(:wedding), name: "Verma")
    expect(import(header + "Verma,Amit,,,,\n").commit).to eq(1)
  end

  it "reads a UTF-8 byte-order mark" do
    csv = "﻿" + header + "शर्मा परिवार,राज,,bride,,\n"
    result = import(csv).preview
    expect(result.errors).to be_empty
    expect(result.rows.first.name).to eq("शर्मा परिवार")
  end

  it "transcodes a Windows-1252 file" do
    csv = (header + "Müller family,José,,both,,\n").encode("Windows-1252").b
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
    rows = Array.new(2001) { |i| "H#{i},G#{i},,,," }.join("\n")
    importer = import(header + rows + "\n")
    expect(importer.preview.errors.size).to eq(1)
    expect(importer.commit).to eq(0)
  end

  it "accepts exactly 2000 rows" do
    rows = Array.new(2000) { |i| "H#{i},G#{i},,,," }.join("\n")
    expect(import(header + rows + "\n").preview.errors).to be_empty
  end

  it "reports a malformed CSV instead of raising" do
    expect(import(header + "\"Sharma,Raj\n").preview.errors).not_to be_empty
  end

  it "undoes the formula-injection guard that the export adds" do
    result = import(header + "Sharma,Raj,,,'+919876543210,\n").preview
    expect(result.rows.first.phone).to eq("+919876543210")
  end

  it "normalizes valid phone numbers to E.164" do
    result = import(header + "Sharma,Raj,,,98765 43210,\n").preview
    expect(result.rows.first.phone).to eq("+919876543210")
  end

  it "reports an invalid phone as a line error" do
    result = import(header + "Sharma,Raj,,,12,\n").preview
    expect(result.errors.map(&:line)).to eq([ 2 ])
    expect(result.errors.first.message).to include("12", "not a valid phone number")
    expect(result.rows).to be_empty
  end

  describe "rows of one household" do
    it "errors on a conflicting side, case-insensitively otherwise equal" do
      expect(import(header + "Sharma,Raj,,bride,,\nSharma,Sita,,groom,,\n").preview.errors.map(&:line)).to eq([ 3 ])
      expect(import(header + "Sharma,Raj,,bride,,\nSharma,Sita,,BRIDE,,\n").preview.errors).to be_empty
    end

    it "errors on a conflicting phone but ignores spaces and dashes" do
      expect(import(header + "Sharma,Raj,,,98765 43210,\nSharma,Sita,,,9123456789,\n").preview.errors.map(&:line)).to eq([ 3 ])
      expect(import(header + "Sharma,Raj,,,+91 98765-43210,\nSharma,Sita,,,+919876543210,\n").preview.errors).to be_empty
    end

    it "uses a side and phone given only on a later row" do
      result = import(header + "Sharma,Raj,,,,\nSharma,Sita,,groom,9876543210,\n").preview
      expect(result.errors).to be_empty
      expect(result.rows.first.side).to eq("groom")
      expect(result.rows.first.phone).to eq("+919876543210")
    end
  end

  it "builds a template with the new columns that imports cleanly" do
    template = described_class.template
    expect(template.lines.first.strip).to eq("household,guest,relation,side,phone,age_group")
    expect(import(template).preview.errors).to be_empty
  end

  it "puts the family phone on the main contact and leaves duplicates off with a warning" do
    create(:guest, household: create(:household, wedding:), phone: "+919876543210")
    csv = "household,guest,phone\nVerma,Anil,+919876543210\nGupta,Rita,+919812345678\n"
    import = described_class.new(wedding, csv)
    expect(import.preview.warnings.map(&:message)).to include(a_string_including("+919876543210"))
    import.commit
    expect(wedding.households.find_by(name: "Gupta").main_contact.phone).to eq("+919812345678")
    expect(wedding.households.find_by(name: "Verma").main_contact.phone).to be_nil
  end

  it "warns when an earlier household in the same file already uses the number" do
    csv = "household,guest,phone\nVerma,Anil,9876543210\nGupta,Rita,+919876543210\n"
    import = described_class.new(wedding, csv)
    expect(import.preview.warnings.map(&:line)).to eq([ 3 ])
    expect(import.commit).to eq(2)
    expect(wedding.households.find_by(name: "Verma").main_contact.phone).to eq("+919876543210")
    expect(wedding.households.find_by(name: "Gupta").main_contact.phone).to be_nil
  end
end
