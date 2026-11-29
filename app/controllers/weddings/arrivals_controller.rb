require "csv"

class Weddings::ArrivalsController < ApplicationController
  include WeddingScoped

  KINDS = %w[arrivals departures].freeze

  def index
    @wedding = Current.wedding
    @kind = KINDS.include?(params[:kind]) ? params[:kind] : "arrivals"
    @from = parse_date(params[:from])
    @to = parse_date(params[:to])
    @rows = Travel::Schedule.new(@wedding).public_send(@kind, from: @from, to: @to)
    respond_to do |format|
      format.html
      format.csv { send_csv }
    end
  end

  private

  def parse_date(value)
    Date.iso8601(value.to_s)
  rescue ArgumentError # Date::Error, and over-long strings
    nil
  end

  def send_csv
    data = CSV.generate do |csv|
      csv << Guests::CsvExport.guard(csv_header)
      @rows.each { |row| csv << Guests::CsvExport.guard(csv_row(row)) }
    end
    send_data "﻿#{data}", type: "text/csv; charset=utf-8", disposition: "attachment",
                               filename: "#{@wedding.slug}-#{@kind}.csv"
  end

  def csv_header
    %w[date time household people count transport_mode transport_number station needs_parking]
  end

  def csv_row(row)
    [ row.date.iso8601, row.time&.strftime("%H:%M"), row.household.name, row.people.join("; "), row.count,
      row.transport_mode, row.transport_number, row.station, row.needs_parking ? "yes" : "no" ]
  end
end
