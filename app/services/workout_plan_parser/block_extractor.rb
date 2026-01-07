module WorkoutPlanParser
  class BlockExtractor
    BATCH_SIZE = 6  # Smaller batches for better parallelism and faster decoding

    TRAINING_DAY_FAST_BATCH_PROMPT = <<~PROMPT
      Extract exercise rows from MULTIPLE training day blocks.

      Rules:
      - Each block is independent
      - Preserve block_id
      - Extract only explicit rows
      - Extract any notes or instructions associated with exercises
      - Do NOT normalize
      - Do NOT interpret
      - Keep values exactly as written
      - Output JSON only

      IMPORTANT - Column Order (left to right):
      1. Exercise Name
      2. Weight (e.g., "50 to 52.5", "60kg", "null" if empty)
      3. Sets (e.g., "1", "2 to 3", "null" if empty)
      4. Reps (e.g., "8", "10 to 12", "null" if empty)
      5. RPE or RIR (e.g., "8", "2", "1.5", "null" if empty) - This is a NUMBER, NOT a weight
      6. Notes (any text after the RPE/RIR column)

      CRITICAL: Weight column contains weight values (numbers with units like "kg" or ranges like "50 to 52.5").
      RIR/RPE column contains intensity values (single numbers like "2", "1.5", "8", "9.5").
      Do NOT confuse RIR/RPE values with weight values. If a number appears in the RIR/RPE column, it goes in "rir", NOT in "weight".
      
      VERY IMPORTANT - Empty RIR/RPE cells:
      - If the RIR/RPE column is BLANK or EMPTY in the source, use "null" (NOT "0")
      - Only use "0" if the source explicitly shows "0" in the RIR/RPE column
      - Empty cells should be "null", not "0" or any other default value

      Format:
      {
        "blocks": [
          {
            "block_id": 1,
            "day_label": "Day 1 or null",
            "rows": [
              {
                "exercise": "Exercise name",
                "weight": "raw text or null",
                "sets": "raw text or null",
                "reps": "raw text or null",
                "rir": "raw text or null",
                "notes": "any notes or instructions for this exercise, or null"
              }
            ]
          }
        ]
      }
    PROMPT

    NOTES_BATCH_PROMPT = <<~PROMPT
      Extract notes from MULTIPLE note blocks.

      Rules:
      - Each block is independent
      - Preserve block_id
      - Do NOT infer scope unless explicit
      - Output JSON only

      Format:
      {
        "blocks": [
          {
            "block_id": 1,
            "scope": "exercise | day | global | unknown",
            "applies_to": [],
            "notes": []
          }
        ]
      }
    PROMPT

    def self.call(blocks, openai_service: nil, progress_tracker: nil)
      new(blocks, openai_service, progress_tracker).call
    end

    def initialize(blocks, openai_service = nil, progress_tracker = nil)
      @blocks = blocks
      @openai = openai_service || ::OpenAIService.new
      @progress_tracker = progress_tracker
    end

    def call
      start_time = Time.current
      Rails.logger.info "WorkoutPlanParser::BlockExtractor: Starting extraction for #{@blocks.size} blocks"
      @progress_tracker&.update(35, "Partitioning blocks...") # Update progress
      
      training_days, notes, others = partition_blocks(@blocks)
      Rails.logger.info "WorkoutPlanParser::BlockExtractor: Partitioned - training_days: #{training_days.size}, notes: #{notes.size}, others: #{others.size}"

      results = []
      
      # Process training days and notes in parallel (they're independent)
      training_thread = Thread.new { process_training_days(training_days) }
      notes_thread = Thread.new { process_notes(notes) }
      
      training_start = Time.current
      training_results = training_thread.value
      training_elapsed = Time.current - training_start
      Rails.logger.info "WorkoutPlanParser::BlockExtractor: Training days processed in #{training_elapsed.round(2)}s"
      results.concat(training_results)
      
      notes_start = Time.current
      notes_results = notes_thread.value
      notes_elapsed = Time.current - notes_start
      Rails.logger.info "WorkoutPlanParser::BlockExtractor: Notes processed in #{notes_elapsed.round(2)}s"
      results.concat(notes_results)
      
      results.concat(preserve_blocks(others))

      total_elapsed = Time.current - start_time
      resolved_count = results.count { |r| r[:status] == 'resolved' }
      unresolved_count = results.count { |r| r[:status] == 'unresolved' }
      Rails.logger.info "WorkoutPlanParser::BlockExtractor: Completed in #{total_elapsed.round(2)}s - Resolved: #{resolved_count}, Unresolved: #{unresolved_count}"
      @progress_tracker&.update(80, "Data extracted from blocks.") # Update progress

      {
        success: true,
        blocks: results.sort_by { |b| b[:block_id] }
      }
    rescue => e
      Rails.logger.error "WorkoutPlanParser::BlockExtractor: Extraction failed - #{e.class}: #{e.message}"
      Rails.logger.error e.backtrace.join("\n")
      @progress_tracker&.update(80, "Extraction failed") # Update progress on error
      {
        success: false,
        blocks: unresolved(@blocks, "unknown", e.message),
        error: e.message
      }
    end

    private

    # -------------------------
    # Partitioning
    # -------------------------

    def partition_blocks(blocks)
      training = []
      notes = []
      others = []

      blocks.each do |b|
        case b[:type]
        when "training_day", "deload" then training << b  # Treat deload blocks as training days
        when "notes" then notes << b
        else others << b
        end
      end

      [training, notes, others]
    end

    # -------------------------
    # Training day processing
    # -------------------------

    def process_training_days(blocks)
      return [] if blocks.empty?

      batches = blocks.each_slice(BATCH_SIZE).to_a
      batch_count = batches.size
      Rails.logger.info "WorkoutPlanParser::BlockExtractor: Processing #{blocks.size} training_day blocks in #{batch_count} batch(es) of #{BATCH_SIZE} (parallel processing)"

      # Track completed batches for progress calculation
      completed_batches = 0
      progress_mutex = Mutex.new

      # Process batches in parallel
      results = batches.map.with_index do |batch, index|
        Thread.new do
          Thread.current[:batch_index] = index + 1
          Thread.current[:batch_size] = batch.size
          batch_start = Time.current
          Rails.logger.info "WorkoutPlanParser::BlockExtractor: [Thread #{Thread.current[:batch_index]}] Starting training_day batch #{Thread.current[:batch_index]}/#{batch_count} (#{Thread.current[:batch_size]} blocks)"

          result = extract_training_day_batch(batch)
          batch_elapsed = Time.current - batch_start
          Rails.logger.info "WorkoutPlanParser::BlockExtractor: [Thread #{Thread.current[:batch_index]}] Training_day batch #{Thread.current[:batch_index]} completed in #{batch_elapsed.round(2)}s"
          
          # Update progress based on completed batches
          progress_mutex.synchronize do
            completed_batches += 1
            # Progress from 35% to 75% based on completion
            progress = 35 + (completed_batches.to_f / batch_count * 40).round
            @progress_tracker&.update(progress, "Extracting training days (#{completed_batches}/#{batch_count} batches complete)...")
          end
          
          result
        end
      end.map(&:value).flatten(1)

      results
    end

    def extract_training_day_batch(batch)
      trimmed = batch.map do |b|
        {
          block_id: b[:block_id],
          raw_text: trim_training_day(b[:raw_text])
        }
      end

      response = @openai.extract_training_day_batch_fast(
        trimmed,
        prompt: TRAINING_DAY_FAST_BATCH_PROMPT
      )

      # Response is already parsed JSON from call_openai_with_retry
      parsed = response.is_a?(Hash) ? response : JSON.parse(response)

      parsed["blocks"].map do |b|
        original_block = batch.find { |x| x[:block_id] == b["block_id"] }
        {
          block_id: b["block_id"],
          type: original_block[:type] || "training_day",  # Preserve original type (deload or training_day)
          status: "resolved",
          raw_text_snippet: original_block[:raw_text]&.first(100),  # Store snippet instead of full text
          data: {
            day_label: b["day_label"],
            exercises: normalize_rows(b["rows"] || [])
          }
        }
      end
    rescue => e
      unresolved(batch, "training_day", e.message)
    end

    # -------------------------
    # Notes processing
    # -------------------------

    def process_notes(blocks)
      return [] if blocks.empty?

      batches = blocks.each_slice(BATCH_SIZE).to_a
      batch_count = batches.size
      Rails.logger.info "WorkoutPlanParser::BlockExtractor: Processing #{blocks.size} notes blocks in #{batch_count} batch(es) of #{BATCH_SIZE} (parallel processing)"

      # Track completed batches for progress calculation
      completed_batches = 0
      progress_mutex = Mutex.new

      # Process batches in parallel
      results = batches.map.with_index do |batch, index|
        Thread.new do
          Thread.current[:batch_index] = index + 1
          Thread.current[:batch_size] = batch.size
          batch_start = Time.current
          Rails.logger.info "WorkoutPlanParser::BlockExtractor: [Thread #{Thread.current[:batch_index]}] Starting notes batch #{Thread.current[:batch_index]}/#{batch_count} (#{Thread.current[:batch_size]} blocks)"

          result = extract_notes_batch(batch)
          batch_elapsed = Time.current - batch_start
          Rails.logger.info "WorkoutPlanParser::BlockExtractor: [Thread #{Thread.current[:batch_index]}] Notes batch #{Thread.current[:batch_index]} completed in #{batch_elapsed.round(2)}s"
          
          # Update progress based on completed batches (notes are processed in parallel with training days)
          # So we don't update progress here - it's already handled by training days
          result
        end
      end.map(&:value).flatten(1)

      results
    end

    def extract_notes_batch(batch)
      response = @openai.extract_notes_batch(batch, prompt: NOTES_BATCH_PROMPT)
      # Response is already parsed JSON from call_openai_with_retry
      parsed = response.is_a?(Hash) ? response : JSON.parse(response)

      parsed["blocks"].map do |b|
        original_block = batch.find { |x| x[:block_id] == b["block_id"] }
        {
          block_id: b["block_id"],
          type: "notes",
          status: "resolved",
          raw_text_snippet: original_block[:raw_text]&.first(100),  # Store snippet instead of full text
          data: {
            scope: b["scope"] || "unknown",
            applies_to: b["applies_to"] || [],
            notes: b["notes"] || []
          }
        }
      end
    rescue => e
      unresolved(batch, "notes", e.message)
    end

    # -------------------------
    # Helpers
    # -------------------------

    def preserve_blocks(blocks)
      blocks.map do |b|
        {
          block_id: b[:block_id],
          type: b[:type],
          status: "preserved",
          raw_text_snippet: b[:raw_text]&.first(100), # Store snippet instead of full text
          data: nil
        }
      end
    end

    def unresolved(blocks, type, error)
      blocks.map do |b|
        {
          block_id: b[:block_id],
          type: type,
          status: "unresolved",
          raw_text_snippet: b[:raw_text]&.first(100),  # Store snippet instead of full text
          data: nil,
          error: error
        }
      end
    end

    def trim_training_day(text)
      # More aggressive trimming: remove empty lines, limit to relevant content
      lines = text.lines.map(&:strip).reject(&:blank?)
      
      # Look for exercise table patterns and take up to 30 lines (was 20)
      # But stop early if we hit a clear separator or end of exercise content
      exercise_lines = []
      lines.each_with_index do |line, index|
        break if index >= 30
        # Stop if we hit a separator (empty line after content, or metadata indicators)
        break if index > 5 && (line.match?(/^(week|day|note)/i) && !line.match?(/exercise/i))
        exercise_lines << line
      end
      
      exercise_lines.join("\n").presence || text.lines.first(25).join
    end

    def normalize_rows(rows)
      rows.map do |r|
        # Extract notes from the row - could be a string or array
        notes_value = r["notes"] || r[:notes]
        notes_array = if notes_value.nil?
          []
        elsif notes_value.is_a?(Array)
          notes_value
        elsif notes_value.is_a?(String)
          # Split by newlines if it's a multi-line note string
          notes_value.split("\n").map(&:strip).reject(&:blank?)
        else
          [notes_value.to_s]
        end
    
        # Extract weight and RIR, with validation to prevent RIR being mistaken for weight
        weight_raw = r["weight"] || r[:weight]
        rir_raw = r["rir"] || r[:rir]
        
        # Validation: If weight looks like a single number without units and RIR is missing,
        # it might be that RIR was put in the weight field
        if weight_raw.present? && rir_raw.blank?
          weight_str = weight_raw.to_s.strip
          # Check if weight is just a number (likely RIR misidentified as weight)
          if weight_str.match?(/^\d+(?:\.\d+)?$/) && !weight_str.match?(/kg|lbs|lb/i)
            # This might actually be RIR, check if it's a reasonable RIR value (0-10)
            possible_rir = weight_str.to_f
            if possible_rir >= 0 && possible_rir <= 10
              # Swap: this is likely RIR, not weight
              rir_raw = weight_str
              weight_raw = nil
              Rails.logger.warn "WorkoutPlanParser::BlockExtractor: Swapped weight and RIR for exercise #{r['exercise'] || r[:exercise]}: weight=#{weight_raw}, rir=#{rir_raw}"
            end
          end
        end
        
        # Validation: If weight contains what looks like RIR (single number 0-10) and RIR is also present,
        # prefer the RIR value and clear weight if it's just the RIR number
        if weight_raw.present? && rir_raw.present?
          weight_str = weight_raw.to_s.strip
          rir_str = rir_raw.to_s.strip
          
          # If weight is just a number matching RIR, it's likely a duplicate
          if weight_str == rir_str && weight_str.match?(/^\d+(?:\.\d+)?$/)
            weight_raw = nil
            Rails.logger.warn "WorkoutPlanParser::BlockExtractor: Removed duplicate RIR from weight field for exercise #{r['exercise'] || r[:exercise]}"
          end
        end
    
        {
        name: r["exercise"] || r[:exercise],
        sets: r["sets"] || r[:sets],
        reps: r["reps"] || r[:reps],
        weight: {
          raw: weight_raw,
          unit: weight_raw&.match?(/kg|lbs/i) ? weight_raw[/(kg|lbs)/i] : nil
        },
        rir: if rir_raw.present?
          rir_str = rir_raw.to_s.strip
          # Check if it's empty/null indicators
          if rir_str.empty? || rir_str.downcase == "null" || rir_str == "-"
            nil
          else
            # Convert to float - this includes "0" which is valid (to failure)
            rir_str.to_f
          end
        else
          nil
        end,
        rpe: nil,
        notes: notes_array
        }
      end
    end
  end
end
