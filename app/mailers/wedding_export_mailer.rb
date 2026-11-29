class WeddingExportMailer < ApplicationMailer
  def ready(export)
    @wedding = export.wedding
    # The authenticated download route, never a storage URL.
    @url = download_wedding_export_url(@wedding, export)
    @hours = (WeddingExport::LIFETIME / 1.hour).to_i
    locale = export.requested_by.locale.presence || @wedding.default_locale
    I18n.with_locale(locale) do
      mail to: export.requested_by.email, subject: t(".subject", wedding: @wedding.title)
    end
  end
end
