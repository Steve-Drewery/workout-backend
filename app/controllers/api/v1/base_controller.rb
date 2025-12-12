module Api
  module V1
    class BaseController < ApplicationController
      include ActionController::MimeResponds
      include ActiveStorage::SetCurrent
      
      before_action :authenticate_user!

      private

      def authenticate_user!
        token = request.headers['Authorization']&.split(' ')&.last
        unless token
          SecurityLogger.log_auth_failure('missing_token', request)
          render json: { error: 'Not authenticated' }, status: :unauthorized
          return
        end

        payload = JwtService.decode(token)
        unless payload
          SecurityLogger.log_auth_failure('invalid_token', request)
          render json: { error: 'Invalid token' }, status: :unauthorized
          return
        end

        @current_user = User.find_by(id: payload[:user_id])
        unless @current_user
          # Don't reveal whether user exists or not in production
          error_message = Rails.env.production? ? 'Authentication failed' : 'User not found'
          SecurityLogger.log_auth_failure('user_not_found', request)
          render json: { error: error_message }, status: :unauthorized
        else
          SecurityLogger.log_auth_success(@current_user.id, request)
        end
      end

      def current_user
        @current_user
      end
    end
  end
end

