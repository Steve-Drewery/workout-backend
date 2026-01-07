module WorkoutPlanParser
  class Assembler
    def self.call(extracted_blocks, openai_service: nil, progress_tracker: nil)
      new(extracted_blocks, openai_service, progress_tracker).call
    end

    def initialize(extracted_blocks, openai_service = nil, progress_tracker = nil)
      @extracted_blocks = extracted_blocks
      @openai_service = openai_service || ::OpenAIService.new
      @progress_tracker = progress_tracker
    end

    def call
      Rails.logger.info "WorkoutPlanParser::Assembler: Starting assembly"
      @progress_tracker&.update(90, "Grouping days and detecting weeks...") # Update progress
      
      training_days = extract_training_days
      Rails.logger.info "WorkoutPlanParser::Assembler: Extracted #{training_days.size} training days"
      notes = extract_notes_blocks
      Rails.logger.info "WorkoutPlanParser::Assembler: Extracted #{notes.size} notes blocks"
      
      # Debug: log first training day structure
      if training_days.any?
        first_day = training_days.first
        Rails.logger.info "WorkoutPlanParser::Assembler: First training day keys: #{first_day.keys.inspect}"
        exercises = first_day[:exercises] || first_day['exercises'] || []
        Rails.logger.info "WorkoutPlanParser::Assembler: First training day has #{exercises.size} exercises"
        if exercises.any?
          first_ex = exercises.first
          Rails.logger.info "WorkoutPlanParser::Assembler: First exercise keys: #{first_ex.keys.inspect}"
          Rails.logger.info "WorkoutPlanParser::Assembler: First exercise name: #{first_ex[:name] || first_ex['name']}"
        end
      end
      
      # Group identical day templates
      day_groups = group_similar_days(training_days)
      
      # Detect weeks via progression
      weeks = detect_weeks(day_groups, training_days)
      
      # Attach notes to exercises
      attach_notes(weeks, notes)
      
      # Detect deload weeks
      mark_deload_weeks(weeks)
      
      result = {
        weeks: weeks.map do |week|
          {
            week_number: week[:week_number],
            is_deload: week[:is_deload] || false,
            days: week[:days].map do |day|
              {
                day_number: day[:day_number],
                exercises: day[:exercises]
              }
            end
          }
        end
      }
      
      total_exercises = weeks.sum { |w| w[:days].sum { |d| d[:exercises].size } }
      Rails.logger.info "WorkoutPlanParser::Assembler: Assembled #{weeks.size} weeks with #{total_exercises} total exercises"
      @progress_tracker&.update(95, "Workout plan assembled.") # Update progress
      
      { success: true, data: result }
    rescue => e
      Rails.logger.error "WorkoutPlanParser::Assembler: Assembly failed - #{e.class}: #{e.message}"
      Rails.logger.error e.backtrace.join("\n")
      @progress_tracker&.update(95, "Assembly failed") # Update progress on error
      { success: false, data: nil, error: e.message }
    end

    private

    def extract_training_days
      blocks = @extracted_blocks.is_a?(Hash) && @extracted_blocks[:blocks] ? @extracted_blocks[:blocks] : @extracted_blocks
      blocks
        .select { |b| (b[:type] == 'training_day' || b[:type] == 'deload') && b[:status] == 'resolved' && b[:data] }
        .map do |b|
          data = b[:data]
          # Mark deload blocks
          data[:is_deload] = true if b[:type] == 'deload'
          data
        end
    end

    def extract_notes_blocks
      blocks = @extracted_blocks.is_a?(Hash) && @extracted_blocks[:blocks] ? @extracted_blocks[:blocks] : @extracted_blocks
      blocks
        .select { |b| b[:type] == 'notes' && b[:status] == 'resolved' && b[:data] }
        .map { |b| b[:data] }
    end

    def group_similar_days(training_days)
      # Simple grouping by exercise names and structure
      # This is a basic implementation - can be enhanced with AI confirmation
      groups = []
      
      training_days.each do |day|
        matched_group = groups.find { |g| days_similar?(g[:template], day) }
        
        if matched_group
          matched_group[:instances] << day
        else
          groups << {
            template: day,
            instances: [day]
          }
        end
      end
      
      groups
    end

    def days_similar?(day1, day2)
      # Check if two days have the same exercise names
      # Handle both symbol and string keys
      ex1 = day1[:exercises] || day1['exercises'] || []
      ex2 = day2[:exercises] || day2['exercises'] || []
      ex1_names = ex1.map { |e| normalize_exercise_name(e[:name] || e['name']) }.sort
      ex2_names = ex2.map { |e| normalize_exercise_name(e[:name] || e['name']) }.sort
      
      ex1_names == ex2_names && ex1_names.size == ex2_names.size
    end
    
    def detect_weeks(day_groups, training_days)
      # Detect week boundaries by finding repeated patterns
      # If days repeat in a pattern (e.g., 4 days then repeat), that's the week length
      week_length = detect_week_length(training_days, day_groups)
      
      # Identify deload days upfront
      deload_day_indices = []
      training_days.each_with_index do |day, index|
        is_deload = day[:is_deload] || day['is_deload'] || false
        deload_day_indices << index if is_deload
      end
      
      first_deload_index = deload_day_indices.first
      last_deload_index = deload_day_indices.last
      
      # Build weeks array
      weeks = []
      week_number = 1
      day_counter = 0
      in_deload_week = false
      
      training_days.each_with_index do |day, index|
        is_deload_day = day[:is_deload] || day['is_deload'] || false
        
        # Skip days with no exercises (e.g., empty deload headers)
        exercises = day[:exercises] || day['exercises'] || []
        if exercises.empty?
          Rails.logger.warn "WorkoutPlanParser::Assembler: Skipping day at index #{index} - no exercises found (type: #{is_deload_day ? 'deload' : 'training_day'})"
          next
        end
        
        should_start_new_week = false
        
        # Start deload week when we hit the first deload day
        if first_deload_index && index == first_deload_index && !in_deload_week
          should_start_new_week = true
          in_deload_week = true
          day_counter = 0
        # End deload week when we're past the last deload day
        elsif in_deload_week && last_deload_index && index > last_deload_index
          should_start_new_week = true
          in_deload_week = false
          day_counter = 0
        # Start new regular week when we've reached the week length
        elsif !in_deload_week && day_counter == week_length && index != first_deload_index
          should_start_new_week = true
          day_counter = 0
        end
        
        if should_start_new_week
          week_number += 1
          week = { week_number: week_number, days: [], is_deload: in_deload_week }
          weeks << week
        elsif weeks.empty?
          week = { week_number: week_number, days: [], is_deload: is_deload_day }
          weeks << week
          in_deload_week = is_deload_day
        end
        
        week = weeks.last
        
        # Determine day number within the week
        if in_deload_week || (first_deload_index && index >= first_deload_index && index <= (last_deload_index || first_deload_index))
          unless in_deload_week
            if weeks.last && weeks.last[:is_deload] != true
              weeks.last[:is_deload] = true
            end
            in_deload_week = true
          end
          day_counter += 1
          day_number = day_counter
        else
          day_counter += 1
          day_number = ((day_counter - 1) % week_length) + 1
        end
        
        week[:days] << {
          day_number: day_number,
          exercises: exercises.map { |ex| normalize_exercise(ex) }
        }
      end
      
      weeks
    end

    def detect_week_length(training_days, day_groups)
      # First, try to detect from day labels (Day 1, Day 2, etc.)
      day_labels = training_days.map { |day| day[:day_label] || day['day_label'] }.compact
      
      # Extract day numbers from labels
      day_numbers = day_labels.map do |label|
        match = label.to_s.match(/Day\s+(\d+)/i)
        match ? match[1].to_i : nil
      end.compact
      
      # If we have day numbers, find the pattern
      if day_numbers.any?
        # Find the highest day number before it repeats
        max_day = day_numbers.max
        if max_day && max_day > 0
          # Check if it's a common split length (3, 4, 5, 6 days)
          if [3, 4, 5, 6].include?(max_day)
            Rails.logger.info "WorkoutPlanParser::Assembler: Detected week length from day labels: #{max_day}"
            return max_day
          end
        end
        
        # Look for repeating patterns
        # If we see Day 1, Day 2, Day 3, Day 4, then Day 1 again, that's a 4-day split
        seen_days = []
        day_numbers.each do |day_num|
          if seen_days.include?(day_num) && seen_days.last != day_num
            # Found a repeat - the length is the number of unique days before the repeat
            week_length = seen_days.size
            if week_length >= 3 && week_length <= 7
              Rails.logger.info "WorkoutPlanParser::Assembler: Detected week length from pattern: #{week_length}"
              return week_length
            end
          end
          seen_days << day_num
        end
      end
      
      # Fallback: analyze day groups to find repeating patterns
      if day_groups.any?
        # Count unique day groups
        unique_groups = day_groups.uniq { |g| g[:exercises] || g['exercises'] }
        
        # If we have a small number of unique groups, that might be the week length
        if unique_groups.size >= 3 && unique_groups.size <= 6
          Rails.logger.info "WorkoutPlanParser::Assembler: Detected week length from day groups: #{unique_groups.size}"
          return unique_groups.size
        end
        
        # Look for repeating patterns in day groups
        group_pattern = []
        day_groups.each do |group|
          group_key = (group[:exercises] || group['exercises'] || []).map { |e| e[:name] || e['name'] }.join('|')
          
          if group_pattern.include?(group_key) && group_pattern.last != group_key
            # Found a repeat
            week_length = group_pattern.size
            if week_length >= 3 && week_length <= 7
              Rails.logger.info "WorkoutPlanParser::Assembler: Detected week length from group pattern: #{week_length}"
              return week_length
            end
          end
          group_pattern << group_key
        end
      end
      
      # Final fallback: analyze training days for repeating exercise patterns
      if training_days.size >= 4
        # Look for the first repeat of exercise patterns
        seen_patterns = []
        training_days.each do |day|
          exercises = day[:exercises] || day['exercises'] || []
          pattern_key = exercises.map { |e| e[:name] || e['name'] }.join('|')
          
          if seen_patterns.include?(pattern_key) && seen_patterns.last != pattern_key
            week_length = seen_patterns.size
            if week_length >= 3 && week_length <= 7
              Rails.logger.info "WorkoutPlanParser::Assembler: Detected week length from exercise pattern: #{week_length}"
              return week_length
            end
          end
          seen_patterns << pattern_key
        end
        
        # If we have a multiple of 4 days, likely a 4-day split
        if training_days.size % 4 == 0 && training_days.size >= 8
          Rails.logger.info "WorkoutPlanParser::Assembler: Detected week length from total days (multiple of 4): 4"
          return 4
        end
      end
      
      # Default to 4 days if we can't determine (common split)
      Rails.logger.warn "WorkoutPlanParser::Assembler: Could not detect week length, defaulting to 4"
      4
    end
    
    def weeks_similar?(week1, week2)
      return false if week1.size != week2.size
      
      # Compare exercise names in each day - allow for some variation
      week1.each_with_index.all? do |day1, index|
        day2 = week2[index]
        
        # Get exercise names
        ex1 = (day1[:exercises] || day1['exercises'] || [])
        ex2 = (day2[:exercises] || day2['exercises'] || [])
        
        ex1_names = ex1.map { |e| normalize_exercise_name(e[:name] || e['name']) }.reject(&:blank?).sort
        ex2_names = ex2.map { |e| normalize_exercise_name(e[:name] || e['name']) }.reject(&:blank?).sort
        
        # Allow match if at least 80% of exercises match (handles minor variations)
        if ex1_names.size == ex2_names.size && ex1_names.size > 0
          matches = (ex1_names & ex2_names).size
          similarity = matches.to_f / ex1_names.size
          similarity >= 0.8
        else
          # If sizes differ, check if core exercises match
          common = ex1_names & ex2_names
          common.size >= [ex1_names.size, ex2_names.size].min * 0.7
        end
      end
    end

    def normalize_exercise(ex)
      # Convert exercise data to final format
      # Handle both symbol and string keys
      sets_val = ex[:sets] || ex['sets']
      reps_val = ex[:reps] || ex['reps']
      weight_val = ex[:weight] || ex['weight']
      rir_val = ex[:rir] || ex['rir']
      rpe_val = ex[:rpe] || ex['rpe']
      name_val = ex[:name] || ex['name']
      notes_val = ex[:notes] || ex['notes']
      
      sets = parse_number_or_range(sets_val)
      reps = parse_reps(reps_val)
      weight = parse_weight(weight_val)
      
      # Convert RIR and RPE to floats, preserving decimals
      # Handle strings, numbers, and nil values
      final_rir = if rir_val.nil?
        nil
      elsif rir_val.is_a?(String)
        # Check if string is blank or represents empty/null
        cleaned = rir_val.strip
        if cleaned.empty? || cleaned.downcase == "null" || cleaned == "-"
          nil
        else
          # Convert string to float, preserving decimals
          rir_val.to_f
        end
      elsif rir_val.is_a?(Numeric)
        # Already numeric, convert to float to preserve decimals
        rir_val.to_f
      else
        nil
      end
      
      final_rpe = if rpe_val.nil?
        nil
      elsif rpe_val.is_a?(String)
        # Check if string is blank or represents empty/null
        cleaned = rpe_val.strip
        if cleaned.empty? || cleaned.downcase == "null" || cleaned == "-"
          nil
        else
          # Convert string to float, preserving decimals
          rpe_val.to_f
        end
      elsif rpe_val.is_a?(Numeric)
        # Already numeric, convert to float to preserve decimals
        rpe_val.to_f
      else
        nil
      end
      
      {
        name: normalize_exercise_name(name_val),
        sets: sets[:value],
        sets_min: sets[:min] || sets[:value],
        sets_max: sets[:max] || sets[:value],
        reps: reps[:value],
        reps_min: reps[:min] || reps[:value],
        reps_max: reps[:max] || reps[:value],
        target_weight: weight[:value],
        target_weight_min: weight[:min] || weight[:value],
        weight_unit: weight[:unit] || 'kg',
        rir: final_rir,
        rpe: final_rpe,
        notes: format_notes(notes_val)
      }
    end

    def parse_number_or_range(value)
      return { value: 1, min: 1, max: 1 } if value.blank?
      
      if value.is_a?(Numeric)
        { value: value.to_i, min: value.to_i, max: value.to_i }
      elsif value.is_a?(String)
        # Handle ranges like "3-5" or "3–5"
        if value.match?(/^\d+\s*[-–]\s*\d+$/)
          parts = value.split(/[-–]/).map(&:strip).map(&:to_i)
          { value: parts[0], min: parts[0], max: parts[1] }
        else
          num = value.to_i
          { value: num, min: num, max: num }
        end
      else
        { value: 1, min: 1, max: 1 }
      end
    end

    def parse_reps(value)
      return { value: 1, min: 1, max: 1 } if value.blank?
      
      # Handle "-" or other invalid string values
      if value.is_a?(String)
        # Remove whitespace and check for invalid values
        cleaned = value.strip
        return { value: 1, min: 1, max: 1 } if cleaned.empty? || cleaned == "-" || cleaned.downcase == "null"
        
        # Handle ranges like "6–8" or "6-8" or "10 to 12"
        if cleaned.match?(/^\d+\s*(?:[-–]|to)\s*\d+$/i)
          parts = cleaned.split(/[-–]|to/i).map(&:strip).map(&:to_i)
          min_val = parts[0] > 0 ? parts[0] : 1
          max_val = parts[1] > 0 ? parts[1] : min_val
          { value: min_val, min: min_val, max: max_val }
        else
          num = cleaned.to_i
          # Ensure reps is always at least 1
          num = 1 if num <= 0
          { value: num, min: num, max: num }
        end
      elsif value.is_a?(Numeric)
        parsed_value = value.to_i
        # Ensure reps is always at least 1
        parsed_value = 1 if parsed_value <= 0
        { value: parsed_value, min: parsed_value, max: parsed_value }
      else
        { value: 1, min: 1, max: 1 }
      end
    end

    def parse_weight(weight_hash)
      return { value: nil, unit: 'kg' } unless weight_hash.is_a?(Hash)
      
      # Handle both symbol and string keys
      raw = weight_hash[:raw] || weight_hash['raw']
      unit = weight_hash[:unit] || weight_hash['unit'] || 'kg'
      
      return { value: nil, unit: unit } if raw.blank?
      
      # Try to extract numeric value from raw string
      # Handle ranges like "50 to 52.5" or "50-52.5" or single values
      raw_clean = raw.to_s.strip
      
      # Check for range patterns first
      if raw_clean.match?(/^\d+(?:\.\d+)?\s*(?:to|[-–])\s*(\d+(?:\.\d+)?)$/i)
        # Range format: "50 to 52.5" or "50-52.5"
        numbers = raw_clean.scan(/\d+(?:\.\d+)?/).map(&:to_f)
        if numbers.size >= 2
          { value: numbers[1], min: numbers[0], max: numbers[1], unit: unit }
        elsif numbers.size == 1
          { value: numbers[0], min: numbers[0], max: numbers[0], unit: unit }
        else
          { value: nil, unit: unit }
        end
      else
        # Single value or multiple numbers
        numbers = raw_clean.scan(/\d+(?:\.\d+)?/).map(&:to_f)
        
        if numbers.size >= 2
          # Use the larger value as target, smaller as min
          min_val, max_val = numbers.minmax
          { value: max_val, min: min_val, max: max_val, unit: unit }
        elsif numbers.size == 1
          { value: numbers[0], min: numbers[0], max: numbers[0], unit: unit }
        else
          { value: nil, unit: unit }
        end
      end
    end

    def convert_rir_to_rpe(rir)
      # Simple conversion: RPE ≈ 10 - RIR
      # This is approximate and may need adjustment
      return nil if rir.nil?
      
      rpe = 10 - rir.to_f
      rpe.clamp(1, 10).round
    end

    def normalize_exercise_name(name)
      return '' if name.blank?
      name.to_s.strip
    end

    def format_notes(notes)
      return nil if notes.blank?
      
      if notes.is_a?(Array)
        notes.reject(&:blank?).join("\n")
      else
        notes.to_s
      end
    end

    def attach_notes(weeks, notes_blocks)
      # Attach notes to exercises based on name matching
      Rails.logger.info "WorkoutPlanParser::Assembler: Attaching #{notes_blocks.size} note blocks to exercises"
      
      notes_blocks.each_with_index do |notes_data, index|
        # Handle both symbol and string keys
        scope = notes_data[:scope] || notes_data['scope']
        applies_to = notes_data[:applies_to] || notes_data['applies_to'] || []
        note_texts = notes_data[:notes] || notes_data['notes'] || []
        
        Rails.logger.info "WorkoutPlanParser::Assembler: Processing note block #{index + 1}: scope=#{scope}, applies_to=#{applies_to.inspect}, notes_count=#{note_texts.is_a?(Array) ? note_texts.size : (note_texts.blank? ? 0 : 1)}"
        
        next if note_texts.empty?
        
        # Convert note_texts array to string for appending
        new_notes_text = format_notes(note_texts)
        
        weeks.each do |week|
          week[:days].each do |day|
            day[:exercises].each do |exercise|
              exercise_name = normalize_exercise_name(exercise[:name])
              
              case scope
              when 'exercise'
                if applies_to.any? { |name| normalize_exercise_name(name) == exercise_name }
                  existing_notes = exercise[:notes].to_s
                  exercise[:notes] = existing_notes.blank? ? new_notes_text : "#{existing_notes}\n#{new_notes_text}"
                  Rails.logger.info "WorkoutPlanParser::Assembler: Attached notes to exercise '#{exercise_name}'"
                end
              when 'day'
                # Attach to all exercises in the day
                existing_notes = exercise[:notes].to_s
                exercise[:notes] = existing_notes.blank? ? new_notes_text : "#{existing_notes}\n#{new_notes_text}"
              when 'global'
                # Attach to all exercises
                existing_notes = exercise[:notes].to_s
                exercise[:notes] = existing_notes.blank? ? new_notes_text : "#{existing_notes}\n#{new_notes_text}"
              when 'unknown'
                # Try to match by name if applies_to is provided
                if applies_to.any? { |name| normalize_exercise_name(name) == exercise_name }
                  existing_notes = exercise[:notes].to_s
                  exercise[:notes] = existing_notes.blank? ? new_notes_text : "#{existing_notes}\n#{new_notes_text}"
                  Rails.logger.info "WorkoutPlanParser::Assembler: Attached notes to exercise '#{exercise_name}' (unknown scope with name match)"
                end
              end
            end
          end
        end
      end
    end

    def mark_deload_weeks(weeks)
      # Detect deload weeks by comparing volume and load
      # This is a simplified implementation
      weeks.each_with_index do |week, index|
        next if index == 0
        
        prev_week = weeks[index - 1]
        
        # Simple check: if volume decreases significantly, mark as deload
        # More sophisticated logic can be added
        week_volume = calculate_week_volume(week)
        prev_volume = calculate_week_volume(prev_week)
        
        if week_volume < prev_volume * 0.7
          week[:is_deload] = true
        end
      end
    end

    def calculate_week_volume(week)
      week[:days].sum do |day|
        day[:exercises].sum do |ex|
          sets = ex[:sets] || 1
          reps = ex[:reps] || 1
          weight = ex[:target_weight] || 0
          sets * reps * weight
        end
      end
    end
  end
end

