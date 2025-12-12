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
    end
  end
end
