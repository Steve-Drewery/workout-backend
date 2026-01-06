module WorkoutPlanParser
  class ProgressTracker
    def initialize(response_stream)
      @response_stream = response_stream
      @last_sent_progress = -1
      @last_sent_stage = nil
      @mutex = Mutex.new # Thread safety for parallel batch processing
    end

    def update(progress, stage)
      @mutex.synchronize do
        # Only allow progress to increase (never decrease)
        progress = [progress, @last_sent_progress].max
        
        # Only send update if progress or stage has changed significantly
        if progress > @last_sent_progress || stage != @last_sent_stage
          message = { progress: progress, stage: stage }.to_json
          @response_stream.write "data: #{message}\n\n"
          @last_sent_progress = progress
          @last_sent_stage = stage
          Rails.logger.info "ProgressTracker: Sent progress update - Stage: #{stage}, Progress: #{progress}%"
        end
      end
    rescue ActionController::Live::ClientDisconnected
      Rails.logger.info "ProgressTracker: Client disconnected during progress update."
      # Stop sending updates if client disconnects
    rescue => e
      Rails.logger.error "ProgressTracker: Error sending progress update: #{e.message}"
    end

    def close
      @response_stream.write "data: {\"progress\":100, \"stage\":\"Complete!\"}\n\n"
      @response_stream.close
      Rails.logger.info "ProgressTracker: Stream closed."
    rescue ActionController::Live::ClientDisconnected
      Rails.logger.info "ProgressTracker: Client disconnected before stream could be gracefully closed."
    rescue => e
      Rails.logger.error "ProgressTracker: Error closing stream: #{e.message}"
    end
  end
end

