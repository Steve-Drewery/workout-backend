class ApplicationController < ActionController::API
  include ActionController::MimeResponds

  rescue_from ActiveRecord::RecordNotFound, with: :not_found
  rescue_from ActiveRecord::RecordInvalid, with: :unprocessable_entity
  rescue_from ActionController::ParameterMissing, with: :bad_request

  private

  def not_found(exception)
    error_message = Rails.env.production? ? 'Resource not found' : exception.message
    render json: { error: error_message }, status: :not_found
  end

  def unprocessable_entity(exception)
    if Rails.env.production?
      render json: { 
        error: "Validation failed", 
        errors: exception.record.errors.full_messages 
      }, status: :unprocessable_entity
    else
      render json: { 
        error: "Validation failed", 
        errors: exception.record.errors.full_messages,
        details: exception.message
      }, status: :unprocessable_entity
    end
  end

  def bad_request(exception)
    error_message = Rails.env.production? ? 'Invalid request' : exception.message
    render json: { error: error_message }, status: :bad_request
  end
end
