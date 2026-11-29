class Weddings::ExportsController < ApplicationController
  include WeddingScoped

  def index
    households = Guests::Filter.new(Current.wedding, params).call
    send_csv Guests::CsvExport.call(Current.wedding, households), "guests"
  end

  def template
    send_csv Guests::CsvImport.template(Current.wedding), "guest-import-template"
  end

  private

  # A BOM lets Excel read Hindi names as UTF-8.
  def send_csv(data, label)
    date = Time.current.in_time_zone(Current.wedding.time_zone).to_date
    send_data "﻿#{data}", type: "text/csv; charset=utf-8", disposition: "attachment",
                               filename: "#{Current.wedding.slug}-#{label}-#{date.iso8601}.csv"
  end
end
