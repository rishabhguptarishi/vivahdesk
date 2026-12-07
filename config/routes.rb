Rails.application.routes.draw do
  resource :session, only: %i[new create destroy] do
    delete :pending, action: :clear_pending
  end
  resource :locale, only: :update, path: "profile/locale"
  resources :weddings, only: %i[index show new create edit update destroy] do
    post :restore, on: :member
    post :regenerate_invite, on: :member
    scope module: :weddings do
      resource :dashboard, only: :show
      resources :arrivals, only: :index
      resources :asks, only: %i[index create show]
      resources :members, only: %i[index update destroy]
      resources :member_invites, only: :create
      resources :households, except: :show do
        post :quick_add, on: :collection
        member do
          post :review
        end
        resource :rsvp, only: %i[edit update], controller: "rsvp_entries"
      end
      resources :guest_requests, only: :index, path: "requests" do
        member do
          post :approve
          post :decline
        end
      end
      resources :imports, only: %i[new create] do
        post :preview, on: :collection
      end
      resources :exports, only: :index do
        get :template, on: :collection
      end
      # Whole-wedding data export (owner only); distinct from the guest CSV above.
      resources :exports, only: :create, controller: "wedding_exports" do
        get :download, on: :member
      end
      resources :vendors do
        member do
          get "files/:file_id", action: :file, as: :file
          delete "files/:file_id", action: :remove_file
        end
      end
      resources :payments, except: %i[index show] do
        post :mark_paid, on: :member
      end
      resources :checklist_tasks, path: "checklist", except: :show do
        post :toggle, on: :member
        post :starter, on: :collection
      end
      resource :budget, only: %i[show update]
      resources :events, except: :show do
        member do
          post :move
          post :duplicate
        end
        resources :menu_items, except: %i[index show new] do
          post :move, on: :member
        end
      end
    end
  end
  # The public invite link: one per wedding, public details and the phone login.
  get "w/:invite_token", to: "guest/invites#show", as: :guest_invite, format: false
  get "w/:invite_token/calendar.ics", to: "guest/invites#calendar", as: :guest_invite_calendar, format: false
  get "w/:invite_token/login", to: "guest/logins#new", as: :new_guest_login, format: false
  post "w/:invite_token/login", to: "guest/logins#create", as: :guest_login, format: false
  delete "w/:invite_token/login", to: "guest/logins#destroy", format: false
  post "w/:invite_token/login/verify", to: "guest/logins#verify", as: :verify_guest_login, format: false
  delete "w/:invite_token/login/pending", to: "guest/logins#change_number", as: :pending_guest_login, format: false
  get "w/:invite_token/login/choose", to: "guest/logins#choose", as: :choose_guest_login, format: false
  post "w/:invite_token/login/choose", to: "guest/logins#pick", format: false
  # Find your family / ask the hosts: only with a verified number (see GuestAuthentication).
  get "w/:invite_token/find", to: "guest/lookups#show", as: :guest_lookup, format: false
  post "w/:invite_token/find", to: "guest/lookups#create", format: false
  post "w/:invite_token/requests", to: "guest/requests#create", as: :guest_requests, format: false
  # The family pages: only with a guest session (see GuestAuthentication).
  get "w/:invite_token/family", to: "guest/rsvps#show", as: :guest_rsvp, format: false
  patch "w/:invite_token/family", to: "guest/rsvps#update", format: false
  post "w/:invite_token/family/push_subscription", to: "guest/push_subscriptions#create", as: :guest_push_subscription, format: false
  delete "w/:invite_token/family/push_subscription", to: "guest/push_subscriptions#destroy", format: false
  post "w/:invite_token/family/login_numbers", to: "guest/login_numbers#create", as: :guest_login_numbers, format: false
  delete "w/:invite_token/family/login_numbers/:id", to: "guest/login_numbers#destroy", as: :guest_login_number, format: false
  post "w/:invite_token/family/asks", to: "guest/asks#create", as: :guest_asks, format: false
  get "w/:invite_token/family/asks/:id", to: "guest/asks#show", as: :guest_ask, format: false

  resources :member_invites, only: :show, param: :token do
    post :accept, on: :member
  end

  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  # get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  get "service-worker.js" => "rails/pwa#service_worker", as: :pwa_service_worker

  # Defines the root path route ("/")
  root "home#show"
end
