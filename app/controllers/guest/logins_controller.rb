class Guest::LoginsController < ApplicationController
  include GuestAuthentication

  def new; end
end
