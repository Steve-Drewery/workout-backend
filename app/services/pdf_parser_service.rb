require 'open3'
require 'json'

class PdfParserService
  def initialize(workout_plan)
    @workout_plan = workout_plan
    @pdf_file = workout_plan.pdf_file
  end

  def parse
    return { error: 'PDF file not attached' } unless @pdf_file.attached?

    begin
      # Download PDF to temp file
      temp_file = Tempfile.new(['workout', '.pdf'])
      temp_file.binmode
      temp_file.write(@pdf_file.download)
      temp_file.rewind

      # Try structured table extraction first
      extraction_result = extract_structured_with_camelot(temp_file.path)
      
      if extraction_result.is_a?(Hash) && extraction_result[:error]
        return { error: extraction_result[:error] }
      end
      
      structured_data = extraction_result
      
      unless structured_data.present? && structured_data[:weeks].present?
        return { 
          error: 'Camelot parsing returned no data. The PDF may not contain tables in a recognizable format, or the tables may not match the expected workout plan structure. Please ensure the PDF contains tables with Week/Day headers and exercise data.'
        }
      end

      parsed_data = normalize_camelot_data(structured_data)
      
      Rails.logger.info "Parsed data structure: #{parsed_data.inspect}"
      Rails.logger.info "Number of weeks: #{parsed_data[:weeks]&.length || 0}"
      
      # Store raw data
      @workout_plan.update(raw_data: parsed_data)
      
      # Create workout days and exercises
      create_workout_structure(parsed_data)
      
      # Reload to get counts
      @workout_plan.reload
      days_count = @workout_plan.workout_days.count
      exercises_count = @workout_plan.workout_days.sum { |d| d.exercises.count }
      
      Rails.logger.info "Final counts - Days: #{days_count}, Exercises: #{exercises_count}"
      
      { success: true, message: "PDF parsed successfully - #{days_count} days, #{exercises_count} exercises" }
    rescue => e
      Rails.logger.error "PDF parsing error: #{e.message}"
      Rails.logger.error e.backtrace.join("\n")
      { error: "Failed to parse PDF: #{e.message}" }
    ensure
      temp_file&.close
      temp_file&.unlink
    end
  end

  private

  def find_python_command
    # Try python3 first, fallback to python
    %w[python3 python].each do |cmd|
      stdout, stderr, status = Open3.capture3(cmd, '--version')
      if status.success? && stdout.include?('Python 3')
        return cmd
      end
    end
    nil
  rescue
    nil
  end

  def extract_structured_with_camelot(pdf_path)
    script_path = Rails.root.join('scripts', 'camelot_extract.py')
    unless File.exist?(script_path)
      return { error: 'Camelot extraction script not found. Please ensure the script is available.' }
    end

    python_cmd = find_python_command
    unless python_cmd
      return { error: 'Python 3 is required but not found. Please install Python 3 to use PDF parsing.' }
    end

    command = [python_cmd, script_path.to_s, pdf_path.to_s]
    stdout, stderr, status = Open3.capture3(*command)

    unless status.success?
      error_msg = "Camelot extraction failed (status #{status.exitstatus})"
      error_msg += ": #{stderr}" if stderr.present?
      Rails.logger.warn error_msg
      return { error: "Camelot extraction failed: #{stderr.presence || 'Unknown error (check server logs)'}" }
    end

    if stdout.blank?
      Rails.logger.warn 'Camelot extraction returned empty output'
      return { error: 'Camelot extraction returned empty output. The PDF may not contain extractable tables.' }
    end

    structured =
      begin
        JSON.parse(stdout, symbolize_names: true)
      rescue JSON::ParserError => e
        Rails.logger.warn "Camelot JSON parse error: #{e.message}"
        Rails.logger.warn "Camelot output was: #{stdout[0..500]}"
        return { error: "Failed to parse Camelot output as JSON: #{e.message}" }
      end

    unless structured.is_a?(Hash)
      Rails.logger.warn "Camelot extraction returned invalid data type: #{structured.class}"
      return { error: 'Camelot extraction returned invalid data format' }
    end

    unless structured[:weeks].is_a?(Array)
      Rails.logger.warn "Camelot extraction returned no weeks array. Keys: #{structured.keys.inspect}"
      return { error: 'Camelot extraction found no workout weeks in the PDF. The PDF may not contain tables in the expected format.' }
    end

    if structured[:weeks].empty?
      Rails.logger.warn 'Camelot extraction returned empty weeks array'
      return { error: 'Camelot extraction found no workout weeks. The PDF tables may not match the expected structure (Week/Day headers with exercise data).' }
    end

    Rails.logger.info "Camelot extracted #{structured[:weeks].length} weeks"
    structured
  rescue Errno::ENOENT => e
    Rails.logger.warn "Camelot script not found or Python unavailable: #{e.message}"
    { error: "Python or Camelot script not available: #{e.message}" }
  rescue => e
    Rails.logger.error "Unexpected Camelot extraction error: #{e.message}"
    Rails.logger.error e.backtrace.join("\n")
    { error: "Unexpected error during Camelot extraction: #{e.message}" }
  end

  def extract_text(reader)
    text = ''
    reader.pages.each_with_index do |page, index|
      page_text = page.text
      text += page_text
      text += "\n"
      Rails.logger.info "Page #{index + 1}: #{page_text.length} characters, first 200 chars: #{page_text[0..200]}"
    end
    Rails.logger.info "Total extracted text length: #{text.length} characters"
    # Save first 2000 chars for debugging
    Rails.logger.info "First 2000 chars of extracted text:\n#{text[0..2000]}"
    text
  end

  def normalize_camelot_data(data)
    normalized_weeks = []

    data[:weeks].each do |week|
      week_number = week[:week].to_i
      # Allow week_number 0 for special weeks like "Deload"
      next if week_number < 0

      normalized_days = []
      Array(week[:days]).each do |day|
        day_number = day[:day].to_i
        next if day_number <= 0

        normalized_exercises = []
        Array(day[:exercises]).each do |exercise|
          name = exercise[:name].to_s.strip
          next if name.blank?

          normalized_exercises << {
            name: name,
            sets: normalize_number(exercise[:sets]),
            sets_min: normalize_number(exercise[:sets_min] || exercise[:sets]),
            sets_max: normalize_number(exercise[:sets_max] || exercise[:sets]),
            reps: normalize_number(exercise[:reps]),
            reps_min: normalize_number(exercise[:reps_min] || exercise[:reps]),
            reps_max: normalize_number(exercise[:reps_max] || exercise[:reps]),
            weight: normalize_decimal(exercise[:weight]),
            weight_min: normalize_decimal(exercise[:weight_min]),
            weight_unit: exercise[:weight] ? 'kg' : nil,
            rpe: normalize_decimal(exercise[:rpe]),
            notes: exercise[:notes].present? ? exercise[:notes].strip : nil
          }
        end

        if normalized_exercises.any?
          note_segments = extract_note_segments(normalized_exercises)
          if note_segments.present?
            normalized_exercises.each_with_index do |ex, idx|
              value = note_segments[idx]
              ex[:notes] = value.present? ? value : nil
            end
          end
        end

        normalized_days << { day: day_number, exercises: normalized_exercises } if normalized_exercises.any?
      end

      if normalized_days.any?
        normalized_week = { week: week_number, days: normalized_days }
        # Preserve week name if it exists (for special weeks like "Deload")
        normalized_week[:name] = week[:name] if week[:name].present?
        normalized_weeks << normalized_week
      end
    end

    { weeks: normalized_weeks, exercises: [] }
  end

  def extract_note_segments(exercises)
    notes = exercises.map { |ex| ex[:notes] }
    return nil if notes.compact.blank?

    if notes.compact.length == exercises.length
      return notes
    end

    source = notes.find { |n| n.present? }
    return nil if source.blank?

    segments = split_notes(source)
    return nil if segments.blank?

    distribute_segments(segments, exercises.length)
  end

  def split_notes(text)
    return [] if text.blank?

    cleaned = text.dup
    cleaned.gsub!(/([A-Z]{2,})([A-Z][a-z])/, '\1| \2')
    cleaned.gsub!(/([a-z0-9\)])([A-Z])/, '\1| \2')
    cleaned.gsub!(/([a-z])(\d)/, '\1| \2')

    segments = cleaned.split('|').map(&:strip)
    segments = segments.flat_map do |segment|
      segment.split(/(?<=\.|\?|!)(?=\s*[A-Z])/).map(&:strip)
    end

    segments.map! { |seg| seg.gsub(/\s+/, ' ').strip }
    segments.reject(&:blank?)
  end

  def distribute_segments(segments, expected_count)
    return Array.new(expected_count) if expected_count.zero?

    if segments.length == expected_count
      return segments
    elsif segments.length == expected_count - 1
      return [nil] + segments
    elsif segments.length > expected_count
      distributed = []
      segments.each_with_index do |segment, idx|
        if idx < expected_count - 1
          distributed << segment
        else
          remainder = segments[idx..-1].join(' ')
          distributed << remainder
          break
        end
      end
      return distributed
    else
      padded = segments.dup
      (expected_count - segments.length).times { padded << nil }
      return padded
    end
  end

  def normalize_number(value)
    return nil if value.nil?
    int_value = value.to_i
    float_value = value.to_f
    float_value == int_value ? int_value : float_value
  end

  def normalize_decimal(value)
    return nil if value.nil?
    float_value = value.to_f
    int_value = float_value.to_i
    float_value == int_value ? int_value : float_value.round(2)
  end

  def parse_workout_data(text)
    # Parser for tabular workout plan format
    # Format: Week headers, Day headers, then tabular exercise data
    # Columns: Exercise Name | Weight | Sets | Reps | RPE | Notes
    
    data = {
      weeks: [],
      exercises: []
    }

    # Split by newlines and preserve structure
    lines = text.split(/\r?\n/).map(&:strip)
    
    current_week = nil
    current_day = nil
    in_exercise_section = false
    header_line_seen = false
    last_exercise = nil

    lines.each_with_index do |line, index|
      line_clean = line.strip
      
      # Match week patterns: "Week 1", "Week 1:", etc.
      if week_match = line_clean.match(/^week\s*(\d+)/i)
        week_num = week_match[1].to_i
        current_week = data[:weeks].find { |w| w[:week] == week_num }
        unless current_week
          current_week = { week: week_num, days: [] }
          data[:weeks] << current_week
        end
        current_day = nil
        in_exercise_section = false
        header_line_seen = false
        last_exercise = nil
        Rails.logger.info "Found Week #{week_num}"
        next
      # Match day patterns: "Day 1", "Day 1:", etc.
      elsif day_match = line_clean.match(/^day\s*(\d+)/i)
        day_num = day_match[1].to_i
        if current_week
          # Check if this day already exists for this week
          existing_day = current_week[:days].find { |d| d[:day] == day_num }
          if existing_day
            # Day already exists - log warning and stop parsing exercises for this day to avoid duplicates
            Rails.logger.warn "Day #{day_num} already exists for Week #{current_week[:week]}. Skipping duplicate day declaration to avoid duplicate exercises."
            # Set current_day to nil to stop parsing exercises
            current_day = nil
            last_exercise = nil
            in_exercise_section = false
            header_line_seen = false
            next
          end
          
          # Create new day
          current_day = { day: day_num, exercises: [] }
          current_week[:days] << current_day
          last_exercise = nil
          
          # Check if header is on the same line as Day (e.g., "Day 1 ... Weight Sets Reps RPE")
          if line_clean.match?(/weight.*sets.*reps/i)
            header_line_seen = true
            in_exercise_section = true
            Rails.logger.info "Found Day #{day_num} for Week #{current_week[:week]} with header on same line"
          else
            # Header might be on next line, so we'll wait for it
            in_exercise_section = false
            header_line_seen = false
            Rails.logger.info "Found Day #{day_num} for Week #{current_week[:week]}"
          end
        end
        next
      # Check for header line: "Weight       Sets     Reps    RPE" (on separate line)
      elsif line_clean.match?(/weight.*sets.*reps/i)
        header_line_seen = true
        in_exercise_section = true
        last_exercise = nil
        Rails.logger.info "Found exercise header line: #{line_clean[0..80]}"
        next
      # Check for "Notes" header (sometimes on separate line)
      elsif line_clean.match?(/^\s*notes\s*$/i) && current_day
        in_exercise_section = true
        Rails.logger.info "Found Notes header"
        next
      end
      
      # Skip empty lines
      next if line_clean.empty?
      
      # Parse exercise lines (has exercise name and numeric data)
      # We need a current_day and either header_seen OR we're in exercise section
      if current_day && (header_line_seen || in_exercise_section)
        # Skip if this looks like a new day or week
        if line_clean.match?(/^(week|day)\s*\d+/i)
          Rails.logger.debug "Skipping line (new day/week): #{line_clean[0..50]}"
          next
        end
        
        # Try to parse as exercise
        exercise_data = parse_tabular_exercise_line(line_clean)
        if exercise_data
          current_day[:exercises] << exercise_data
          last_exercise = exercise_data
          Rails.logger.info "Added exercise: #{exercise_data[:name]} - Sets: #{exercise_data[:sets]}, Reps: #{exercise_data[:reps]}#{exercise_data[:weight] ? ", Weight: #{exercise_data[:weight]}" : ""}#{exercise_data[:rpe] ? ", RPE: #{exercise_data[:rpe]}" : ""}"
        elsif last_exercise && line_clean.length > 5 && 
              !line_clean.match?(/^\d/) && 
              !line_clean.match?(/^(week|day)\s*\d+/i) &&
              !line_clean.match?(/weight|sets|reps|rpe/i)
          # This might be a continuation of notes from the previous exercise
          if last_exercise[:notes]
            last_exercise[:notes] += " #{line_clean}"
          else
            last_exercise[:notes] = line_clean
          end
          Rails.logger.info "Added notes continuation to #{last_exercise[:name]}: #{line_clean[0..50]}"
        elsif line_clean.length > 3 && 
              !line_clean.match?(/^(week|day)\s*\d+/i) &&
              !line_clean.match?(/weight|sets|reps|rpe|notes/i) &&
              line_clean.match?(/[a-zA-Z]/)  # Has letters, might be an exercise
          # Debug: log lines that should be exercises but aren't being parsed
          Rails.logger.warn "Failed to parse exercise line (current_day=#{!!current_day}, header_seen=#{header_line_seen}, in_section=#{in_exercise_section}): #{line_clean[0..100]}"
        end
      elsif current_day && !header_line_seen && !in_exercise_section
        # We have a day but no header yet - this might be the header line or an exercise
        # If it looks like it has numbers and text, try parsing it
        if line_clean.match?(/\d/) && line_clean.match?(/[a-zA-Z]/) && line_clean.length > 5
          Rails.logger.warn "Line after Day but before header: #{line_clean[0..100]}"
        end
      end
    end

    Rails.logger.info "Parsed #{data[:weeks].sum { |w| w[:days].sum { |d| d[:exercises].length } }} exercises across #{data[:weeks].length} weeks"
    data
  end

  def parse_tabular_exercise_line(line)
    # Parse tabular format: Exercise Name | Weight | Sets | Reps | RPE | Notes
    # Example: "Low Bar Squats               50 to 52.5      1       8"
    # Example: "Tempo Squat                     37.5      2 to 3     6           3-1-2 tempo..."
    
    # Skip header lines and empty lines
    return nil if line.match?(/weight.*sets.*reps/i) || line.match?(/^\s*notes\s*$/i)
    
    # Split by multiple spaces (2+ spaces indicate column separation, but be flexible)
    # The PDF uses variable spacing, so we need to handle 2+ spaces
    # Try splitting by 2+ spaces first, but also handle cases with fewer spaces
    parts = line.split(/\s{2,}/).map(&:strip).reject(&:empty?)
    
    # If we don't get enough parts with 2+ spaces, try splitting by any whitespace
    # and then group consecutive non-numeric parts as the exercise name
    if parts.length < 2
      # Try a different approach - split by whitespace and reconstruct
      all_parts = line.split(/\s+/).reject(&:empty?)
      if all_parts.length >= 3
        # First few parts might be the exercise name, rest are data
        # Look for the first numeric part to separate name from data
        name_parts = []
        data_start_idx = nil
        all_parts.each_with_index do |part, idx|
          # Check if this part looks like numeric data (weight, sets, reps, etc.)
          if part.match?(/^\d+(?:\.\d+)?$/) || part.match?(/^\d+\s+to\s+\d+/) || part.match?(/to/)
            data_start_idx = idx
            break
          else
            name_parts << part
          end
        end
        
        if data_start_idx && name_parts.any?
          parts = [name_parts.join(' ')] + all_parts[data_start_idx..-1]
        else
          parts = all_parts
        end
      end
    end
    
    if parts.length >= 2
      merged_parts = []
      i = 0
      while i < parts.length
        part = parts[i]
        next_part = parts[i + 1]
        next_next_part = parts[i + 2]

        # If part itself starts with "to" and has trailing text, split it
        if part.match?(/^to\s+\d+(?:\.\d+)?\s+.+$/i)
          range_match = part.match(/^to\s+(\d+(?:\.\d+)?)(.*)$/i)
          if range_match
            merged_parts << "to #{range_match[1]}"
            remainder = range_match[2].strip
            merged_parts << remainder unless remainder.empty?
            i += 1
            next
          end
        end

        # Handle patterns like "2" + "to 3" -> "2 to 3"
        if part.match?(/^\d+(?:\.\d+)?$/) && next_part&.match?(/^to\s+\d+(?:\.\d+)?(?:\s+.+)?$/i)
          range_match = next_part.match(/^to\s+(\d+(?:\.\d+)?)(.*)$/i)
          if range_match
            merged_parts << "#{part} to #{range_match[1]}"
            remainder = range_match[2].strip
            merged_parts << remainder unless remainder.empty?
            i += 2
            next
          end
        end

        # Handle patterns like "2" + "to" + "3" -> "2 to 3"
        if part.match?(/^\d+(?:\.\d+)?$/) && next_part&.match?(/^to$/i) && next_next_part&.match?(/^\d+(?:\.\d+)?(?:\s+.+)?$/)
          range_token = "#{part} to #{next_next_part.split.first}"
          merged_parts << range_token
          remainder = next_next_part.split(' ', 2)[1]
          merged_parts << remainder.strip unless remainder.nil? || remainder.strip.empty?
          i += 3
          next
        end

        # Handle patterns like "to" + "3" where previous token already captured range
        if part.match?(/^to$/i) && next_part&.match?(/^\d+(?:\.\d+)?(?:\s+.+)?$/)
          if merged_parts.any?
            previous = merged_parts.pop
            range_token = "#{previous} to #{next_part.split.first}"
            merged_parts << range_token
            remainder = next_part.split(' ', 2)[1]
            merged_parts << remainder.strip unless remainder.nil? || remainder.strip.empty?
          else
            merged_parts << "to #{next_part.split.first}"
            remainder = next_part.split(' ', 2)[1]
            merged_parts << remainder.strip unless remainder.nil? || remainder.strip.empty?
          end
          i += 2
          next
        end

        merged_parts << part
        i += 1
      end

      parts = merged_parts
    end
    
    return nil if parts.length < 2
    
    Rails.logger.info "Parsing line: #{line[0..80]}"
    Rails.logger.info "Split into #{parts.length} parts: #{parts.inspect}"
    
    # First part is the exercise name (may contain single spaces)
    name = parts[0].strip
    return nil if name.empty? || name.match?(/^(week|day)\s*\d+/i) || name.match?(/^weight|sets|reps|rpe$/i)
    
    # Column order is consistent: Exercise Name | Weight | Sets | Reps | RPE | Notes
    # Parse in strict order: Weight (optional) | Sets | Reps | RPE (optional) | Notes
    weight = nil
    sets = nil
    reps = nil
    rpe = nil
    notes_parts = []
    
    # Helper to extract max value from range (e.g., "2 to 3" -> 3, "10.5 to 12.5" -> 12.5)
    extract_range_values = lambda do |str, as_integer: false|
      numbers = str.scan(/\d+(?:\.\d+)?/)
      return nil if numbers.empty?

      values =
        if as_integer
          numbers.map(&:to_i)
        else
          numbers.map(&:to_f)
      end

      {
        min: values.min,
        max: values.max
      }
    end
    
    # Track numeric data
    weight_range = nil
    weight_unit = nil
    sets_range = nil
    reps_range = nil
    rpe_value = nil
    weight = nil
    sets = nil
    reps = nil
    numeric_candidates = []
    numeric_types = []
    numeric_index = 0

    weight_col_index = nil

    (1...parts.length).each do |idx|
      part = parts[idx]
      stripped_part = part.strip

      # Attempt to detect weight first (contains decimal, range, or explicit unit / value >= 12)
      if weight.nil?
        weight_candidate = extract_range_values.call(stripped_part, as_integer: false)
        if weight_candidate && (
             stripped_part.match?(/kg|lb/i) ||
             stripped_part.match?(/\d+\.\d+/) ||
             (weight_candidate[:max] && weight_candidate[:max] >= 12)
           )
          weight_range = weight_candidate.dup
          if stripped_part.match?(/lb/i)
            weight_range[:min] = (weight_range[:min] / 2.20462).round(2) if weight_range[:min]
            weight_range[:max] = (weight_range[:max] / 2.20462).round(2) if weight_range[:max]
          else
            weight_range[:min] = weight_range[:min].round(2) if weight_range[:min]
            weight_range[:max] = weight_range[:max].round(2) if weight_range[:max]
          end
          weight = weight_range[:max]
          weight_unit = 'kg'
          weight_col_index = idx
          next
        end
      end
      
      # Numeric range/value candidates (sets, reps, possibly rpe)
      if stripped_part.match?(/^\d+(?:\.\d+)?(?:\s*(?:to|-)\s*\d+(?:\.\d+)?)?$/)
        column_type =
          if weight_col_index.nil?
            case numeric_index
            when 0 then 'sets'
            when 1 then 'reps'
            else 'unknown'
            end
          else
            case numeric_index
            when 0 then 'sets'
            when 1 then 'reps'
            else 'unknown'
        end
      end
        numeric_types << column_type
        numeric_candidates << stripped_part
        numeric_index += 1
        next
      end
      
      notes_parts << stripped_part
    end

    numeric_candidates.each_with_index do |token, index|
      range = extract_range_values.call(token, as_integer: true)
      next unless range
      case numeric_types[index]
      when 'sets'
        if sets.nil?
          sets_range = range
          sets = range[:max]
        next
      end
      when 'reps'
        if reps.nil?
          reps_range = range
          reps = range[:max]
          next
        end
      when 'unknown'
        if rpe_value.nil? && token.match?(/^\d+(?:\.\d+)?$/)
          possible_rpe = token.to_f
          if possible_rpe >= 1 && possible_rpe <= 10
            rpe_value = possible_rpe
            next
          end
        end
      end
    end
    
    notes = notes_parts.join(' ').strip.gsub(/\s+/, ' ')
    notes = nil if notes.empty?
    
    unless name && (sets || reps || rpe_value || weight)
      Rails.logger.info "Rejected: name=#{name}, sets=#{sets}, reps=#{reps}, weight=#{weight}, rpe=#{rpe_value}"
      return nil
    end
    
    result = {
      name: name,
      sets: sets,
      sets_min: sets_range ? sets_range[:min] : sets,
      sets_max: sets_range ? sets_range[:max] : sets,
      reps: reps,
      reps_min: reps_range ? reps_range[:min] : reps,
      reps_max: reps_range ? reps_range[:max] : reps,
      weight: weight,
      weight_min: weight_range ? weight_range[:min] : nil,
      weight_unit: weight_unit,
      rpe: rpe_value ? (rpe_value.to_f == rpe_value.to_i ? rpe_value.to_i : rpe_value.to_f) : nil,
      notes: notes
    }
    
    Rails.logger.info "Successfully parsed exercise: #{result.inspect}"
    result
  end

  def parse_exercise_line(line, pending_name = nil)
    # Improved exercise parser
    # Handles formats like:
    # "3x5 @ 100lbs RPE 8"
    # "Exercise Name: 3x5 @ 100lbs RPE 8 Notes"
    # "3 x 5 @ 100 lbs RPE 8"
    # "3×5 @ 100kg RPE 8"
    # "3x5-8" (sets x reps range)
    # "3x5@100" (no space)
    
    # Extract sets x reps (handles both 'x' and '×', and ranges like "5-8")
    sets_reps = line.match(/(\d+)\s*[x×]\s*(\d+(?:-\d+)?)/i)
    return nil unless sets_reps
    
    sets = sets_reps[1].to_i
    reps_str = sets_reps[2]
    # Handle rep ranges like "5-8" - take the first number
    reps = reps_str.split('-').first.to_i
    
    # Extract weight - handles various formats: @ 100lbs, @100lbs, 100lbs, 100 kg, etc.
    weight = nil
    weight_patterns = [
      /@\s*(\d+(?:\.\d+)?)\s*(?:lbs?|kg|kg\s*)/i,
      /@(\d+(?:\.\d+)?)(?!\s*[a-z])/i, # @100 (no unit, but not followed by letters)
      /(\d+(?:\.\d+)?)\s*(?:lbs?|kg|lb\.?|kg\.?)\s*(?!.*rpe)/i,
      /weight[:\s]+(\d+(?:\.\d+)?)/i,
      /(\d+(?:\.\d+)?)\s*(?:lbs?|kg)\b/i # Standalone weight with unit
    ]
    
    weight_patterns.each do |pattern|
      if match = line.match(pattern)
        weight = match[1].to_f
        break
      end
    end
    
    # Extract RPE - handles: RPE 8, RPE: 8, RPE8, etc.
    rpe = nil
    rpe_patterns = [
      /rpe[:\s]*(\d+)/i,
      /r\.?p\.?e\.?[:\s]*(\d+)/i
    ]
    
    rpe_patterns.each do |pattern|
      if match = line.match(pattern)
        rpe = match[1].to_i
        break
      end
    end
    
    # Extract exercise name
    name = 'Unknown Exercise'
    
    # Try to find name before the sets/reps pattern
    if name_match = line.match(/^(.+?)(?:\s+\d+\s*[x×])/i)
      name = name_match[1].strip
      # Clean up common prefixes/suffixes
      name = name.gsub(/[:\-]\s*$/, '').strip
      # Remove common prefixes
      name = name.gsub(/^(exercise|ex|name)[:\s]+/i, '').strip
    elsif pending_name
      name = pending_name.strip
    end
    
    # Extract notes - everything after the main exercise data
    notes = nil
    
    # Look for notes after weight or RPE
    notes_patterns = [
      /(?:@\s*\d+(?:\.\d+)?\s*(?:lbs?|kg)|rpe[:\s]*\d+)\s+(.+)$/i,
      /(?:@\s*\d+(?:\.\d+)?\s*(?:lbs?|kg)|rpe[:\s]*\d+)\s*[:\-]\s*(.+)$/i
    ]
    
    notes_patterns.each do |pattern|
      if match = line.match(pattern)
        potential_notes = match[1].strip
        # Only use as notes if it doesn't look like more exercise data
        unless potential_notes.match?(/\d+\s*[x×]\s*\d+/i)
          notes = potential_notes
          break
        end
      end
    end
    
    # Clean up name - remove common prefixes
    name = name.gsub(/^(exercise|ex)[:\s]+/i, '').strip
    name = name.empty? ? 'Unknown Exercise' : name

    {
      name: name,
      sets: sets,
      reps: reps,
      weight: weight,
      rpe: rpe,
      notes: notes
    }
  end

  def create_workout_structure(parsed_data)
    Rails.logger.info "create_workout_structure called with #{parsed_data[:weeks]&.length || 0} weeks"
    return unless parsed_data[:weeks]

    total_days = 0
    total_exercises = 0

    parsed_data[:weeks].each do |week_data|
      Rails.logger.info "Processing Week #{week_data[:week]} with #{week_data[:days]&.length || 0} days"
      week_data[:days].each do |day_data|
        total_days += 1
        Rails.logger.info "Processing Day #{day_data[:day]} with #{day_data[:exercises]&.length || 0} exercises"
        
        begin
          # Create or find workout day
          workout_day = @workout_plan.workout_days.find_or_create_by!(
            week_number: week_data[:week],
            day_number: day_data[:day]
          )
          
          Rails.logger.info "Created/found workout day: Week #{week_data[:week]} Day #{day_data[:day]} (ID: #{workout_day.id})"

          # Clear existing exercises for this day (in case of re-parse)
          workout_day.exercises.destroy_all

          # Create exercises
          day_data[:exercises].each_with_index do |exercise_data, index|
            total_exercises += 1
            begin
              exercise = workout_day.exercises.create!(
                name: exercise_data[:name] || 'Unknown Exercise',
                sets: exercise_data[:sets] || exercise_data[:sets_max] || 1,
                sets_min: exercise_data[:sets_min] || exercise_data[:sets] || 1,
                sets_max: exercise_data[:sets_max] || exercise_data[:sets] || 1,
                reps: exercise_data[:reps] || exercise_data[:reps_max] || 1,
                reps_min: exercise_data[:reps_min] || exercise_data[:reps] || 1,
                reps_max: exercise_data[:reps_max] || exercise_data[:reps] || 1,
                target_weight: exercise_data[:weight],
                target_weight_min: exercise_data[:weight_min] || exercise_data[:weight],
                weight_unit: exercise_data[:weight_unit] || 'kg',
                rpe: exercise_data[:rpe],
                notes: exercise_data[:notes],
                order_position: index + 1
              )
              Rails.logger.info "Created exercise: #{exercise.name} (ID: #{exercise.id}, Sets: #{exercise.sets}, Reps: #{exercise.reps}, Weight: #{exercise.target_weight}, RPE: #{exercise.rpe})"
            rescue => e
              Rails.logger.error "Failed to create exercise: #{e.message}"
              Rails.logger.error "Exercise data: #{exercise_data.inspect}"
              Rails.logger.error e.backtrace.join("\n")
              raise
            end
          end
        rescue => e
          Rails.logger.error "Failed to create workout day: #{e.message}"
          Rails.logger.error "Day data: #{day_data.inspect}"
          Rails.logger.error e.backtrace.join("\n")
          raise
        end
      end
    end

    Rails.logger.info "Created #{total_days} workout days and #{total_exercises} exercises"
  end
end

