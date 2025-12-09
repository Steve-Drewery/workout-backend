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
          render json: { error: 'Not authenticated' }, status: :unauthorized
          return
        end

        payload = JwtService.decode(token)
        unless payload
          render json: { error: 'Invalid token' }, status: :unauthorized
          return
        end

        @current_user = User.find_by(id: payload[:user_id])
        unless @current_user
          render json: { error: 'User not found' }, status: :unauthorized
        end
      end

      def current_user
        @current_user
      end
    end
  end
end

