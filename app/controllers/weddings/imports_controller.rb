class Weddings::ImportsController < ApplicationController
  include WeddingScoped

  def new; end

  def preview
    file = params[:file]
    return redirect_to(new_wedding_import_path(Current.wedding), alert: t(".no_file")) unless file.respond_to?(:read)

    @import = Guests::CsvImport.new(Current.wedding, file)
    @result = @import.preview
  end

  def create
    import = Guests::CsvImport.new(Current.wedding, params[:csv].to_s)
    @result = import.preview
    if @result.errors.any?
      render :preview, status: :unprocessable_content
    else
      redirect_to wedding_households_path(Current.wedding), notice: t(".imported", count: import.commit)
    end
  end
end
