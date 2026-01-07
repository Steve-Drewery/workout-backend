require_relative '../../../services/open_ai_service'
require_relative '../../../services/workout_plan_parser/progress_tracker'

module Api
  module V1
    class ChatController < BaseController
      include ActionController::Live # Include ActionController::Live for SSE

      def process_file
        unless params[:file]
          render json: { error: 'No file provided' }, status: :bad_request
          return
        end
      
        file = params[:file]
        file_type = file.content_type
        
        file_content = if file_type == 'application/pdf'
          file.read.force_encoding('BINARY')
        else
          file.read
        end
      
        # Get chat context if provided - parse JSON string from FormData
        chat_context = []
        if params[:chat_messages].present?
          begin
            chat_messages = JSON.parse(params[:chat_messages])
            chat_context = chat_messages.map { |m| { role: m['role'] || m[:role], content: m['content'] || m[:content] } }
          rescue JSON::ParserError => e
            Rails.logger.warn "Failed to parse chat_messages: #{e.message}"
            chat_context = []
          end
        end
      
        # Set headers for Server-Sent Events
        response.headers['Content-Type'] = 'text/event-stream'
        response.headers['Cache-Control'] = 'no-cache'
        response.headers['X-Accel-Buffering'] = 'no'
      
        progress_tracker = WorkoutPlanParser::ProgressTracker.new(response.stream)
      
        begin
          service = ::OpenAIService.new
          parsed_data = service.process_workout_plan_file(
            file_content, 
            file.original_filename, 
            file_type, 
            progress_tracker: progress_tracker,
            chat_context: chat_context
          )
          
          if parsed_data
            response.stream.write "data: #{ { success: true, data: parsed_data, message: 'File processed successfully' }.to_json }\n\n"
          else
            response.stream.write "data: #{ { error: 'Failed to parse workout plan from file' }.to_json }\n\n"
          end
        rescue Net::ReadTimeout, Net::OpenTimeout => e
          Rails.logger.error "Chat file processing timeout: #{e.message}"
          response.stream.write "data: #{ { error: 'The request timed out. This might be because the file is very large or the OpenAI API is slow. Please try a smaller file or try again later.', timeout: true }.to_json }\n\n"
        rescue ActionController::Live::ClientDisconnected
          Rails.logger.info "Client disconnected during file processing."
        rescue => e
          Rails.logger.error "Chat file processing error: #{e.message}"
          Rails.logger.error e.backtrace.join("\n")
          response.stream.write "data: #{ { error: e.message }.to_json }\n\n"
        ensure
          progress_tracker.close
        end
      end

      def progress
        request_id = params[:request_id]
        
        progress_tracker = WorkoutPlanParser::ProgressTracker.new(request_id)
        progress_data = progress_tracker.get_progress
        
        render json: {
          stage: progress_data[:stage] || 'unknown',
          progress: progress_data[:progress] || 0
        }
      rescue => e
        Rails.logger.error "Progress check error: #{e.message}"
        render json: { error: 'Failed to get progress' }, status: :internal_server_error
      end

      def message
        # Parse messages from JSON string in FormData
        messages = []
        if params[:messages].present?
          begin
            messages = JSON.parse(params[:messages])
          rescue JSON::ParserError => e
            Rails.logger.warn "Failed to parse messages: #{e.message}"
            messages = []
          end
        end
        
        user_message = params[:message]
        file = params[:file]
      
        unless user_message.present?
          render json: { error: 'Message is required' }, status: :bad_request
          return
        end
      
        begin
          service = ::OpenAIService.new
          
          # Extract file content if file is provided
          file_text = nil
          if file.present?
            file_type = file.content_type
            file_content = if file_type == 'application/pdf'
              file.read.force_encoding('BINARY')
            else
              file.read
            end
            file_text = service.extract_text_from_file(file_content, file_type)
          end
          
          response = service.chat_message(messages, user_message, file_text: file_text)
          
          render json: {
            success: true,
            message: response,
            has_workout_plan: extract_workout_plan_from_response(response)
          }
        rescue => e
          Rails.logger.error "Chat message error: #{e.message}"
          render json: { error: e.message }, status: :internal_server_error
        end
      end

      private

      def extract_workout_plan_from_response(response)
        # Check if response contains workout plan JSON
        return false if response.blank?
        
        # Look for JSON structure in response
        json_match = response.match(/\{[\s\S]*"weeks"[\s\S]*\}/)
        return true if json_match
        
        # Check for common workout plan indicators
        response.include?('"weeks"') || response.include?('"exercises"')
      end
    end
  end
end

