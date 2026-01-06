module WorkoutPlanParser
  class Segmenter
    # Fast regex-based segmentation - no AI calls
    # More specific patterns to avoid false matches
    DAY_PATTERNS = [
      /^Day\s+(\d+)/i,                    # "Day 1" at start of line
      /^DAY\s+(\d+)/i,                    # "DAY 1" at start of line
      /\bDay\s+(\d+)\b/i,                 # "Day 1" anywhere (word boundaries)
      /Week\s+\d+[,\s]+Day\s+(\d+)/i,     # "Week 1 Day 1"
      /Week\s+\d+[:\s]+Day\s+(\d+)/i,     # "Week 1: Day 1"
    ].freeze

    WEEK_PATTERNS = [
      /^Week\s+(\d+)/i,                   # "Week 1" at start of line
      /\bWeek\s+(\d+)\s*$/i,              # "Week 1" at end of line
    ].freeze

    DELOAD_PATTERNS = [
      /\bdeload\b/i,
      /\bdeload\s+week\b/i,
      /\bunload\s+week\b/i,
      /^deload/i,
    ].freeze

    NOTES_PATTERNS = [
      /\b(?:note|notes|instruction|instructions|tip|tips|reminder|reminders)\s*:/i,
      /^note[s]?:/i,
      /\b(?:important|remember|caution|warning)\s*:/i,
    ].freeze

    METADATA_PATTERNS = [
      /^(?:program|plan|workout)\s*(?:name|title)/i,
      /^(?:author|coach|trainer)/i,
      /^(?:duration|length|period)/i,
    ].freeze

    def self.call(text, openai_service: nil, progress_tracker: nil)
      new(text, openai_service, progress_tracker).call
    end

    def initialize(text, openai_service = nil, progress_tracker = nil)
      @text = text
      @openai_service = openai_service # Not used, but kept for interface compatibility
      @progress_tracker = progress_tracker
    end

    def call
      start_time = Time.current
      Rails.logger.info "WorkoutPlanParser::Segmenter: Starting fast regex-based segmentation for text length #{@text.length}"
      @progress_tracker&.update(18, "Analyzing document structure...") # Update progress

      blocks = segment_with_regex(@text)

      total_elapsed = Time.current - start_time
      Rails.logger.info "WorkoutPlanParser::Segmenter: Successfully segmented into #{blocks.size} blocks in #{total_elapsed.round(3)}s total"
      log_block_types(blocks)
      @progress_tracker&.update(25, "Document segmented.") # Update progress

      { success: true, blocks: blocks }
    rescue => e
      Rails.logger.error "WorkoutPlanParser::Segmenter: Segmentation failed - #{e.class}: #{e.message}"
      Rails.logger.error e.backtrace.join("\n")
      @progress_tracker&.update(25, "Segmentation failed") # Update progress on error

      # Return raw text as a single unknown block on failure
      {
        success: false,
        blocks: [
          {
            block_id: 1,
            type: 'unknown',
            raw_text: @text
          }
        ],
        error: e.message
      }
    end

    private

    def segment_with_regex(text)
      lines = text.lines
      blocks = []
      current_block = nil
      block_id = 1

      lines.each_with_index do |line, line_index|
        line_stripped = line.strip
        next if line_stripped.blank?

        block_type = detect_block_type(line_stripped, line_index, lines)

        # CRITICAL: Always start a NEW block when we detect a training_day pattern
        # This ensures each "Day X" or "Week X Day Y" gets its own block
        if block_type == 'training_day'
          # Save previous block if exists
          if current_block && current_block[:raw_text].present?
            current_block[:raw_text] = current_block[:raw_text].strip
            blocks << current_block
          end

          # Start new training_day block
          current_block = {
            block_id: block_id,
            type: 'training_day',
            raw_text: line
          }
          block_id += 1
        elsif block_type && (!current_block || current_block[:type] != block_type)
          # Start new block for other types (deload, notes, metadata)
          if current_block && current_block[:raw_text].present?
            current_block[:raw_text] = current_block[:raw_text].strip
            blocks << current_block
          end

          current_block = {
            block_id: block_id,
            type: block_type,
            raw_text: line
          }
          block_id += 1
        elsif current_block
          # Continue current block
          current_block[:raw_text] += line
        else
          # No block started yet, create unknown block
          current_block = {
            block_id: block_id,
            type: 'unknown',
            raw_text: line
          }
          block_id += 1
        end
      end

      # Add final block
      if current_block && current_block[:raw_text].present?
        current_block[:raw_text] = current_block[:raw_text].strip
        blocks << current_block
      end

      # Post-process: classify unknown blocks near training days as training_day
      blocks = classify_unknown_blocks(blocks)

      blocks
    end

    def detect_block_type(line, line_index, all_lines)
      # Check for deload first (most specific)
      return 'deload' if DELOAD_PATTERNS.any? { |pattern| line.match?(pattern) }

      # Check for training day - be aggressive about detecting day patterns
      # Look for explicit day markers first
      if DAY_PATTERNS.any? { |pattern| line.match?(pattern) }
        return 'training_day'
      end

      # Check for week patterns that indicate a new training day
      if WEEK_PATTERNS.any? { |pattern| line.match?(pattern) }
        # If this looks like "Week X Day Y" or just "Week X" at start of line, it's a training day
        if line.match?(/^Week\s+\d+/i) || line.match?(/Week\s+\d+.*Day\s+\d+/i)
          return 'training_day'
        end
      end

      # Check for notes (often have colons or keywords)
      return 'notes' if NOTES_PATTERNS.any? { |pattern| line.match?(pattern) }

      # Check for metadata (at the beginning usually)
      if line_index < 5 && METADATA_PATTERNS.any? { |pattern| line.match?(pattern) }
        return 'metadata'
      end

      nil # Unknown - will be classified later
    end

    def exercise_like_line?(line)
      # Patterns that suggest exercise data:
      # - Contains numbers followed by "x" or "×" (sets x reps)
      # - Contains weight units (kg, lbs, lb)
      # - Contains exercise-related keywords
      exercise_patterns = [
        /\d+\s*[x×]\s*\d+/,  # Sets x reps
        /\d+\s*(?:kg|lbs?)\b/i,  # Weight
        /\b(?:squat|deadlift|bench|press|row|pull|push|curl|extension|raise|fly)\b/i,  # Exercise names
        /\b(?:sets?|reps?|rpe|rir)\b/i,  # Exercise terminology
      ]

      exercise_patterns.any? { |pattern| line.match?(pattern) }
    end


    def classify_unknown_blocks(blocks)
      blocks.map.with_index do |block, index|
        if block[:type] == 'unknown'
          # If surrounded by training_day blocks, classify as training_day
          prev_type = index > 0 ? blocks[index - 1][:type] : nil
          next_type = index < blocks.size - 1 ? blocks[index + 1][:type] : nil

          if prev_type == 'training_day' || next_type == 'training_day'
            block[:type] = 'training_day'
          elsif prev_type == 'deload' || next_type == 'deload'
            block[:type] = 'deload'
          end
        end

        block
      end
    end

    def log_block_types(blocks)
      type_counts = blocks.group_by { |b| b[:type] }.transform_values(&:count)
      Rails.logger.info "WorkoutPlanParser::Segmenter: Block type distribution: #{type_counts.inspect}"
    end
  end
end
