# Fail at boot rather than on the first guest list render. Asset precompilation
# (Dockerfile) runs with SECRET_KEY_BASE_DUMMY and has no APP_HOST.
Rails.application.config.after_initialize do |app|
  AppHost.verify!(host: app.config.x.app_host) unless ENV["SECRET_KEY_BASE_DUMMY"].present?
end
