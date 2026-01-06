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
      
      Rails.logger.info "WorkoutPlanParser::Assembler: Detected week length: #{week_length} days"
      
      weeks = []
      week_number = 1
      
      training_days.each_with_index do |day, index|
        day_number = (index % week_length) + 1
        
        if day_number == 1 && index > 0
          week_number += 1
        end
        
        week = weeks.find { |w| w[:week_number] == week_number }
        
        unless week
          week = { week_number: week_number, days: [], is_deload: false }
          weeks << week
        end
        
        # Check if this day is from a deload block
        is_deload_day = day[:is_deload] || day['is_deload'] || false
        week[:is_deload] = true if is_deload_day
        
        # Handle both symbol and string keys
        exercises = day[:exercises] || day['exercises'] || []
        week[:days] << {
          day_number: day_number,
          exercises: exercises.map { |ex| normalize_exercise(ex) }
        }
      end
      
      weeks
    end
    
    def detect_week_length(training_days, day_groups)
      # Strategy 1: If we have day groups, use the number of unique templates as week length
      if day_groups.any?
        unique_templates = day_groups.size
        Rails.logger.info "WorkoutPlanParser::Assembler: Found #{unique_templates} unique day templates"
        
        # If we have a reasonable number of unique templates (3-7), use it as week length
        # This is the most reliable indicator - if we have 4 unique day patterns, it's likely a 4-day program
        if unique_templates >= 3 && unique_templates <= 7
          # Verify by checking if we have at least one full cycle
          if training_days.size >= unique_templates
            # Optionally verify pattern repetition if we have enough data
            if training_days.size >= unique_templates * 2
              first_week = training_days[0...unique_templates]
              second_week = training_days[unique_templates...unique_templates * 2]
              
              if weeks_similar?(first_week, second_week)
                Rails.logger.info "WorkoutPlanParser::Assembler: Verified #{unique_templates}-day pattern with repetition"
                return unique_templates
              end
            end
            
            # Even without verification, if we have unique templates, trust it
            Rails.logger.info "WorkoutPlanParser::Assembler: Using #{unique_templates} unique templates as week length"
            return unique_templates
          end
        end
      end
      
      # Strategy 2: Look for common patterns (4, 3, 5, 6, 7 days per week)
      # Check 4 first since it's common for training programs
      [4, 3, 5, 6, 7].each do |candidate_length|
        if training_days.size >= candidate_length * 2
          first_week = training_days[0...candidate_length]
          second_week = training_days[candidate_length...candidate_length * 2]
          
          if weeks_similar?(first_week, second_week)
            Rails.logger.info "WorkoutPlanParser::Assembler: Detected pattern repetition at length #{candidate_length}"
            return candidate_length
          end
        end
      end
      
      # Strategy 3: Default to total days if small, or 7 if large
      if training_days.size <= 7
        training_days.size
      else
        7 # Default fallback
      end
    end
    
    def weeks_similar?(week1, week2)
      return false if week1.size != week2.size
      
      # Compare exercise names in each day
      week1.each_with_index.all? do |day1, index|
        day2 = week2[index]
        days_similar?(day1, day2)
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
      
      # Preserve RIR if present, otherwise use RPE
      # Only convert RIR to RPE if RPE is explicitly provided or RIR is not present
      final_rir = rir_val
      final_rpe = if rpe_val
        rpe_val
      elsif rir_val
        # If RIR is present but no RPE, keep RIR and don't convert
        nil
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
      
      if value.is_a?(Numeric)
        { value: value.to_i, min: value.to_i, max: value.to_i }
      elsif value.is_a?(String)
        # Handle ranges like "6–8" or "6-8"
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

    def parse_weight(weight_hash)
      return { value: nil, unit: 'kg' } unless weight_hash.is_a?(Hash)
      
      # Handle both symbol and string keys
      raw = weight_hash[:raw] || weight_hash['raw']
      unit = weight_hash[:unit] || weight_hash['unit'] || 'kg'
      
      return { value: nil, unit: unit } if raw.blank?
      
      # Try to extract numeric value from raw string
      # This is a simple implementation - can be enhanced
      numbers = raw.scan(/\d+(?:\.\d+)?/).map(&:to_f)
      
      if numbers.size >= 2
        { value: numbers[1], min: numbers[0], max: numbers[1], unit: unit }
      elsif numbers.size == 1
        { value: numbers[0], min: numbers[0], max: numbers[0], unit: unit }
      else
        { value: nil, unit: unit }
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

