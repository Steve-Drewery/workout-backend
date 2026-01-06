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
          
          # Validate required payload fields
          email = payload['email']&.strip
          name = payload['name']&.strip
          
          if email.blank?
            Rails.logger.error "Google OAuth: Email is missing from token payload"
            return render json: { error: 'Email is required' }, status: :bad_request
          end
          
          if name.blank?
            Rails.logger.error "Google OAuth: Name is missing from token payload"
            return render json: { error: 'Name is required' }, status: :bad_request
          end
          
          # Find or create user by google_id
          user = User.find_or_initialize_by(google_id: payload['sub'])
          
          # Check for email conflict - if email is already taken by a different user
          existing_user_by_email = User.find_by(email: email)
          if existing_user_by_email && existing_user_by_email.id != user.id
            Rails.logger.error "Google OAuth: Email conflict - email #{email} already exists for user ID #{existing_user_by_email.id} (current user ID: #{user.id || 'new'})"
            return render json: { error: 'Email already in use' }, status: :conflict
          end
          
          # Log user state before update
          Rails.logger.info "Google OAuth: User state - persisted: #{user.persisted?}, id: #{user.id}, current email: #{user.email}, new email: #{email}"
          
          # Update or set user attributes
          user.email = email
          user.name = name
          user.avatar_url = payload['picture'] if payload['picture'].present?
          
          # Ensure role is set (use attribute accessor that handles missing columns)
          if user.has_attribute?(:role)
            user.role ||= 'user'
          else
            # Role column doesn't exist - this is a schema issue, migration needs to run
            Rails.logger.error "Google OAuth: Role column missing from users table - migration needs to be run"
            return render json: { error: 'Server configuration error' }, status: :internal_server_error
          end
          
          # Validate before saving to get better error messages
          unless user.valid?
            Rails.logger.error "Google OAuth: User validation failed - #{user.errors.full_messages.join(', ')}"
            Rails.logger.error "Google OAuth: User attributes - email: #{user.email}, name: #{user.name}, google_id: #{user.google_id}, role: #{user.role}, persisted: #{user.persisted?}"
            return render json: { 
              error: 'Failed to create/update user', 
              details: user.errors.full_messages 
            }, status: :unprocessable_entity
          end
          
          # Save user (will create if new, update if existing)
          begin
            user.save!
          rescue ActiveRecord::RecordInvalid => e
            Rails.logger.error "Google OAuth: Record invalid - #{e.message}"
            Rails.logger.error "Google OAuth: User errors - #{user.errors.full_messages.join(', ')}"
            return render json: { 
              error: 'Failed to create/update user', 
              details: user.errors.full_messages 
            }, status: :unprocessable_entity
          rescue ActiveRecord::RecordNotUnique => e
            Rails.logger.error "Google OAuth: Record not unique - #{e.message}"
            # Check which unique constraint was violated
            if e.message.include?('email')
              return render json: { error: 'Email already in use' }, status: :conflict
            elsif e.message.include?('google_id')
              return render json: { error: 'Google ID already in use' }, status: :conflict
            else
              return render json: { error: 'Duplicate record' }, status: :conflict
            end
          end
          
          Rails.logger.info "Google OAuth: User saved successfully - ID: #{user.id}, Email: #{user.email}"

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

