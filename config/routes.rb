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
      
      resources :workout_plans, only: [:index, :show, :create, :destroy] do
        collection do
          post 'upload_pdf', to: 'workout_plans#upload_pdf'
        end
        member do
          post 'reparse_pdf', to: 'workout_plans#reparse_pdf'
        end
      end

      resources :workout_sessions, only: [:index, :show, :create, :update, :destroy] do
        collection do
          get 'check_existing', to: 'workout_sessions#check_existing'
        end
        member do
          post 'log_exercise', to: 'workout_sessions#log_exercise', as: 'log_exercise'
          delete 'exercise_logs/:log_id', to: 'workout_sessions#delete_log', as: 'delete_log'
        end
      end

      get 'progress/exercise/:exercise_id', to: 'progress#exercise_progress'
      get 'progress/overall', to: 'progress#overall_progress'
      get 'progress/pr', to: 'progress#pr_progress'
      get 'progress/logged_exercises', to: 'progress#logged_exercises'
      get 'progress/statistics', to: 'progress#statistics'
    end
  end
end
