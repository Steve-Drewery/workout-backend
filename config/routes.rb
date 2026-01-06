Rails.application.routes.draw do
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # API routes
  namespace :api do
    namespace :v1 do
      post 'auth/google', to: 'auth#google_oauth'
      get 'auth/me', to: 'auth#me'
      delete 'auth/account', to: 'auth#destroy'
      
      resources :workout_plans, only: [:index, :show, :create, :update, :destroy] do
        collection do
          post 'upload_pdf', to: 'workout_plans#upload_pdf'
        end
        member do
          post 'reparse_pdf', to: 'workout_plans#reparse_pdf'
          post 'set_current', to: 'workout_plans#set_current'
        end
        resources :workout_days, only: [:create, :update, :destroy] do
          resources :exercises, only: [:create, :update, :destroy]
        end
      end

      resources :workout_sessions, only: [:index, :show, :create, :update, :destroy] do
        collection do
          get 'check_existing', to: 'workout_sessions#check_existing'
        end
        resources :exercise_logs, only: [:create, :destroy]
      end

      resources :progress, only: [] do
        collection do
          get 'exercise/:exercise_id', to: 'progress#exercise_progress', as: 'exercise'
          get 'overall', to: 'progress#overall_progress'
          get 'pr', to: 'progress#pr_progress'
          get 'logged_exercises', to: 'progress#logged_exercises'
          get 'statistics', to: 'progress#statistics'
        end
      end

      resources :suggestions, only: [:index, :create]

      # User profile and role management
      patch 'users/toggle_coach', to: 'users#toggle_coach'
      get 'users/profile', to: 'users#profile'

      # Connection requests
      resources :connection_requests, only: [:index, :create, :update, :destroy] do
        member do
          post 'accept', to: 'connection_requests#accept'
          post 'reject', to: 'connection_requests#reject'
        end
      end

      # Connections (coach-client relationships)
      resources :connections, only: [:index, :destroy]

      # Conversations and messages
      resources :conversations, only: [:index, :show, :create] do
        resources :messages, only: [:index, :create]
        member do
          post 'mark_read', to: 'conversations#mark_read'
        end
      end

      # Shared plans
      resources :shared_plans, only: [:index, :create] do
        member do
          post 'accept', to: 'shared_plans#accept'
          post 'reject', to: 'shared_plans#reject'
        end
      end

      # Notifications
      resources :notifications, only: [:index, :update] do
        collection do
          get 'unread_count', to: 'notifications#unread_count'
          post 'mark_all_read', to: 'notifications#mark_all_read'
        end
        member do
          post 'mark_read', to: 'notifications#mark_read'
        end
      end

      # Coach client data access
      namespace :coach do
        resources :clients, only: [:index, :show] do
          member do
            get 'workouts', to: 'clients#workouts'
            get 'prs', to: 'clients#prs'
            get 'statistics', to: 'clients#statistics'
            get 'history', to: 'clients#history'
          end
        end
      end

      # ChatGPT plan creation
      post 'plans/create_with_chat', to: 'workout_plans#create_with_chat'
      post 'chat/process_file', to: 'chat#process_file'
      post 'chat/message', to: 'chat#message'
      get 'chat/progress/:request_id', to: 'chat#progress', as: 'chat_progress'
    end
  end
end
