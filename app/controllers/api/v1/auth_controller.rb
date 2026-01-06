module Api
  module V1
    class AuthController < ApplicationController
      include ActionController::MimeResponds
      
      # No authentication required for google_oauth endpoint
      def google_oauth
        id_token = auth_params[:id_token]
        
        if id_token.blank?
          Rails.logger.error "Google OAuth: ID token is blank"
          return render json: { error: 'ID token is required' }, status: :bad_request
        end

        google_client_id = ENV.fetch('GOOGLE_CLIENT_ID', '')
        if google_client_id.blank?
          Rails.logger.error "Google OAuth: GOOGLE_CLIENT_ID is not set"
          return render json: { error: 'Server configuration error' }, status: :internal_server_error
        end

        begin
          # Verify the Google ID token
          validator = GoogleIDToken::Validator.new
          payload = validator.check(id_token, google_client_id)
          
          # Log authentication without exposing email (privacy/GDPR compliance)
          Rails.logger.info "Google OAuth: Token verified for user ID #{payload['sub']}"
          
          # Find or create user
          user = User.find_or_create_by(google_id: payload['sub']) do |u|
            u.email = payload['email']
            u.name = payload['name']
            u.avatar_url = payload['picture']
          end

          # Update user info if it changed
          user.update(
            email: payload['email'],
            name: payload['name'],
            avatar_url: payload['picture']
          )

          # Generate JWT token
          token = JwtService.encode({ user_id: user.id, email: user.email })

          render json: {
            token: token,
            user: {
              id: user.id,
              email: user.email,
              name: user.name,
              avatar_url: user.avatar_url,
              role: user.role
            }
          }
        rescue GoogleIDToken::ValidationError => e
          Rails.logger.error "Google OAuth: Token validation failed - #{e.message}"
          # Don't expose error details in production
          error_response = Rails.env.production? ? 
            { error: 'Invalid token' } : 
            { error: 'Invalid token', details: e.message }
          render json: error_response, status: :unauthorized
        rescue => e
          Rails.logger.error "Google OAuth: Unexpected error - #{e.class}: #{e.message}"
          Rails.logger.error e.backtrace.join("\n")
          # Don't expose error details in production
          error_response = Rails.env.production? ? 
            { error: 'Authentication failed' } : 
            { error: 'Authentication failed', details: e.message }
          render json: error_response, status: :internal_server_error
        end
      end

      def me
        user = current_user
        if user
          render json: {
            id: user.id,
            email: user.email,
            name: user.name,
            avatar_url: user.avatar_url,
            current_plan_id: user.current_plan_id,
            role: user.role
          }
        else
          render json: { error: 'Not authenticated' }, status: :unauthorized
        end
      end

      def destroy
        user = current_user
        unless user
          return render json: { error: 'Not authenticated' }, status: :unauthorized
        end

        # Delete all associated data (cascade deletes should handle this via model associations)
        user.destroy

        render json: { message: 'Account deleted successfully' }, status: :ok
      rescue => e
        Rails.logger.error "Account deletion failed: #{e.message}"
        render json: { error: 'Failed to delete account', details: e.message }, status: :internal_server_error
      end

      private

      def auth_params
        params.permit(:id_token)
      end

      def current_user
        token = request.headers['Authorization']&.split(' ')&.last
        return nil unless token

        payload = JwtService.decode(token)
        return nil unless payload

        User.find_by(id: payload[:user_id])
      end
    end
  end
end

