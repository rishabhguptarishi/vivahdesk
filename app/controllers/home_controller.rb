class HomeController < ApplicationController
  def show
    redirect_to weddings_path
  end
end
