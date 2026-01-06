require 'net/http'
require 'json'
require 'uri'
require 'pdf/reader'
require 'stringio'

class OpenAIService
  API_URL = 'https://api.openai.com/v1/chat/completions'

  def initialize
    @api_key = ENV['OPENAI_API_KEY']
    raise 'OPENAI_API_KEY environment variable is not set' if @api_key.blank?
  end

  def process_workout_plan_file(file_content, filename, file_type, progress_tracker: nil)
    # Convert file to text (for PDFs, we'll need to extract text first)
    text_content = extract_text_from_file(file_content, file_type)
    
    # Use new 3-stage pipeline
    process_with_pipeline(text_content, progress_tracker: progress_tracker)
  end

  def process_with_pipeline(text_content, progress_tracker: nil)
    Rails.logger.info "OpenAIService: Starting 3-stage pipeline for text length #{text_content.length}"
    
    progress_tracker&.update(5, "Extracting text...") # Initial progress for text extraction
    
    # Stage 1: Semantic Segmentation
    progress_tracker&.update(15, "Segmenting document...")
    segmentation_result = WorkoutPlanParser::Segmenter.call(text_content, openai_service: self, progress_tracker: progress_tracker)
    blocks = segmentation_result[:blocks]
    
    unless segmentation_result[:success]
      Rails.logger.warn "OpenAIService: Segmentation failed, using fallback blocks"
    end
    
    # Stage 2: Block Extraction
    progress_tracker&.update(30, "Extracting exercise data...")
    extraction_result = WorkoutPlanParser::BlockExtractor.call(blocks, openai_service: self, progress_tracker: progress_tracker)
    extracted_blocks = extraction_result[:blocks] || extraction_result
    
    # Stage 3: Program Assembly
    progress_tracker&.update(85, "Assembling workout plan...")
    assembly_result = WorkoutPlanParser::Assembler.call(extracted_blocks, openai_service: self, progress_tracker: progress_tracker)
    
    if assembly_result[:success]
      progress_tracker&.update(100, "Complete!")
      Rails.logger.info "OpenAIService: Pipeline completed successfully"
      assembly_result[:data]
    else
      Rails.logger.error "OpenAIService: Assembly failed"
      progress_tracker&.update(100, "Failed")
      nil
    end
  rescue => e
    Rails.logger.error "OpenAIService: Pipeline error - #{e.class}: #{e.message}"
    Rails.logger.error e.backtrace.join("\n")
    progress_tracker&.update(100, "Error")
    raise "Failed to process workout plan: #{e.message}"
  end

  def chat_message(messages, user_message)
    system_prompt = build_system_prompt
    all_messages = [
      { role: 'system', content: system_prompt },
      *messages.map { |m| { role: m['role'] || 'user', content: m['content'] } },
      { role: 'user', content: user_message }
    ]
    
    response = call_openai_with_messages(all_messages)
    response['choices']&.first&.dig('message', 'content')
  end

  private

  def extract_text_from_file(file_content, file_type)
    case file_type
    when 'text/plain', 'text'
      file_content.force_encoding('UTF-8').encode('UTF-8', invalid: :replace, undef: :replace)
    when 'application/pdf', 'pdf'
      # Extract text from PDF using pdf-reader
      begin
        # PDF::Reader needs binary content
        binary_content = file_content.force_encoding('BINARY')
        io = StringIO.new(binary_content)
        reader = PDF::Reader.new(io)
        text_content = reader.pages.map(&:text).join("\n")
        
        # Limit text content to prevent extremely long prompts
        # OpenAI has token limits (~128k tokens for gpt-4o-mini), so we'll cap at ~50,000 characters
        if text_content.length > 50_000
          Rails.logger.warn "PDF text content is very long (#{text_content.length} chars), truncating to 50,000 chars"
          text_content = text_content[0..50_000] + "\n\n[Content truncated due to length...]"
        end
        
        text_content.force_encoding('UTF-8').encode('UTF-8', invalid: :replace, undef: :replace)
      rescue => e
        Rails.logger.error "PDF extraction error: #{e.message}"
        Rails.logger.error e.backtrace.join("\n")
        raise "Failed to extract text from PDF: #{e.message}"
      end
    else
      file_content.force_encoding('UTF-8').encode('UTF-8', invalid: :replace, undef: :replace)
    end
  end

  def build_system_prompt
    <<~PROMPT
      You are a helpful assistant that helps users create workout plans. 
      You can help users:
      1. Process uploaded workout plan files (PDFs, text files) and convert them into structured workout plans
      2. Create new workout plans through conversation
      3. Modify and adjust existing workout plans based on user feedback
      
      When processing workout plans, extract the following information:
      - Week numbers and day numbers
      - Exercise names
      - Sets (can be a range like 3-5 or a single number)
      - Reps (can be a range like 5-8 or a single number)
      - Weight (with unit: kg or lbs)
      - RPE (Rate of Perceived Exertion, 1-10)
      - Notes (any additional instructions)
      
      Always respond in a helpful and friendly manner. When you've extracted or created a complete workout plan, 
      format it as JSON with the following structure:
      {
        "weeks": [
          {
            "week_number": 1,
            "days": [
              {
                "day_number": 1,
                "exercises": [
                  {
                    "name": "Exercise Name",
                    "sets": 3,
                    "sets_min": 3,
                    "sets_max": 5,
                    "reps": 5,
                    "reps_min": 5,
                    "reps_max": 8,
                    "target_weight": 100,
                    "target_weight_min": 90,
                    "weight_unit": "kg",
                    "rpe": 8,
                    "notes": "Any notes here"
                  }
                ]
              }
            ]
          }
        ]
      }
    PROMPT
  end

  def build_workout_plan_prompt(text_content)
    <<~PROMPT
      Please analyze this workout plan and extract all the information into a structured JSON format.
      
      The workout plan content:
      #{text_content}
      
      Extract:
      - Week numbers and day numbers
      - Exercise names
      - Sets (can be ranges like 3-5)
      - Reps (can be ranges like 5-8)
      - Weight with unit (kg or lbs, convert lbs to kg)
      - RPE (1-10 scale)
      - Notes
      
      Return ONLY valid JSON in the format specified in the system prompt. Do not include any explanation or markdown formatting.
    PROMPT
  end

  def call_openai(prompt)
    uri = URI(API_URL)
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = true
    http.read_timeout = 180 # 3 minutes timeout for large PDFs
    http.open_timeout = 10 # 10 second connection timeout

    request = Net::HTTP::Post.new(uri.path)
    request['Authorization'] = "Bearer #{@api_key}"
    request['Content-Type'] = 'application/json'

    body = {
      model: 'gpt-4o-mini',
      messages: [
        { role: 'system', content: build_system_prompt },
        { role: 'user', content: prompt }
      ],
      temperature: 0.3,
      response_format: { type: 'json_object' }
    }

    request.body = body.to_json
    
    Rails.logger.info "Calling OpenAI API with prompt length: #{prompt.length}"
    start_time = Time.current
    
    begin
      response = http.request(request)
      elapsed = Time.current - start_time
      Rails.logger.info "OpenAI API response received in #{elapsed.round(2)}s: #{response.code}"

      if response.code == '200'
        JSON.parse(response.body)
      else
        Rails.logger.error "OpenAI API error: #{response.code} - #{response.body}"
        raise "OpenAI API error: #{response.body}"
      end
    rescue Net::ReadTimeout => e
      Rails.logger.error "OpenAI API timeout: #{e.message}"
      raise "OpenAI API request timed out. The file might be too large or complex. Please try a smaller file or try again."
    rescue => e
      Rails.logger.error "OpenAI API request failed: #{e.class} - #{e.message}"
      Rails.logger.error e.backtrace.join("\n")
      raise "OpenAI API request failed: #{e.message}"
    end
  end

  def call_openai_with_messages(messages)
    uri = URI(API_URL)
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = true
    http.read_timeout = 120 # 2 minutes timeout
    http.open_timeout = 10  # 10 seconds to establish connection

    request = Net::HTTP::Post.new(uri.path)
    request['Authorization'] = "Bearer #{@api_key}"
    request['Content-Type'] = 'application/json'

    body = {
      model: 'gpt-4o-mini',
      messages: messages,
      temperature: 0.7
    }

    request.body = body.to_json
    
    Rails.logger.info "Calling OpenAI API with #{messages.length} messages"
    start_time = Time.current
    
    begin
      response = http.request(request)
      elapsed = Time.current - start_time
      Rails.logger.info "OpenAI API response received in #{elapsed.round(2)}s: #{response.code}"

      if response.code == '200'
        JSON.parse(response.body)
      else
        Rails.logger.error "OpenAI API error: #{response.code} - #{response.body}"
        raise "OpenAI API error: #{response.body}"
      end
    rescue Net::ReadTimeout => e
      Rails.logger.error "OpenAI API timeout: #{e.message}"
      raise "Request to OpenAI timed out. The file might be too large or the API is slow. Please try a smaller file or try again."
    rescue Net::OpenTimeout => e
      Rails.logger.error "OpenAI API connection timeout: #{e.message}"
      raise "Could not connect to OpenAI API. Please check your internet connection and try again."
    rescue => e
      Rails.logger.error "OpenAI API error: #{e.class} - #{e.message}"
      raise "OpenAI API error: #{e.message}"
    end
  end

  def parse_workout_plan_response(response)
    content = response['choices']&.first&.dig('message', 'content')
    return nil if content.blank?

    # Try to parse JSON from the response
    json_match = content.match(/\{[\s\S]*\}/)
    if json_match
      JSON.parse(json_match[0])
    else
      # If no JSON found, try to parse the whole content
      JSON.parse(content)
    end
  rescue JSON::ParserError => e
    Rails.logger.error "Failed to parse OpenAI response: #{e.message}"
    Rails.logger.error "Response content: #{content}"
    nil
  end

  # New pipeline methods for 3-stage parsing (public methods for WorkoutPlanParser)

  public

  def segment_document(text)
    prompt = <<~PROMPT
      You are a document segmentation engine.

      Split the input text into logical blocks.

      Each block must be classified as ONE of:
      - training_day
      - progression_change
      - notes
      - deload
      - metadata
      - unknown

      CRITICAL RULES:
      - Create a SEPARATE block for EACH training day, even if they appear similar or repeat
      - Do NOT merge multiple training days into a single block
      - Do NOT infer or normalize data
      - Do NOT merge similar blocks
      - Do NOT invent weeks or structure
      - Preserve original wording inside each block
      - If you see "Week 1 Day 1", "Week 1 Day 2", "Week 2 Day 1", etc., each is a SEPARATE block
      - If you see repeated day structures, each occurrence is a SEPARATE block
      - Output valid JSON only

      Return an array of blocks in this format:
      {
        "blocks": [
          {
            "block_id": 1,
            "type": "training_day",
            "raw_text": "verbatim text from document"
          }
        ]
      }

      Input text:
      #{text}
    PROMPT

    call_openai_with_params(
      prompt: prompt,
      system_prompt: 'You are a document segmentation engine. Output only valid JSON.',
      temperature: 0.1,
      response_format: { type: 'json_object' }
    )
  end

  def extract_training_day(raw_text)
    prompt = <<~PROMPT
      Extract structured data from this training day block.

      Rules:
      - Extract ONLY what is explicitly written
      - Missing values → null
      - Do NOT convert units
      - Do NOT infer RPE from RIR
      - Keep weight as raw string
      - Output valid JSON only

      Return JSON in this format:
      {
        "day_label": "Day 1 or null",
        "exercises": [
          {
            "name": "Exercise Name",
            "sets": 3,
            "reps": "6–8",
            "weight": {
              "raw": "60 to 65",
              "unit": "kg | lbs | null"
            },
            "rir": 2,
            "rpe": null,
            "notes": []
          }
        ]
      }

      Training day text:
      #{raw_text}
    PROMPT

    call_openai_with_params(
      prompt: prompt,
      system_prompt: 'You are a data extraction engine. Extract only explicitly written data. Output only valid JSON.',
      temperature: 0.1,
      response_format: { type: 'json_object' }
    )
  end

  def extract_notes(raw_text)
    prompt = <<~PROMPT
      Extract structured data from this notes block.

      Rules:
      - Do NOT attach notes to exercises yet
      - Determine scope only if explicitly stated
      - If unclear → scope = "unknown"
      - Output valid JSON only

      Return JSON in this format:
      {
        "scope": "exercise | day | global | unknown",
        "applies_to": ["Exercise Name"],
        "notes": ["Note text"]
      }

      Notes text:
      #{raw_text}
    PROMPT

    call_openai_with_params(
      prompt: prompt,
      system_prompt: 'You are a data extraction engine. Extract only explicitly written data. Output only valid JSON.',
      temperature: 0.1,
      response_format: { type: 'json_object' }
    )
  end

  # Batch extraction methods for efficiency
  def extract_training_day_batch(blocks)
    blocks_json = blocks.map do |block|
      {
        block_id: block[:block_id],
        raw_text: block[:raw_text]
      }
    end.to_json

    prompt = <<~PROMPT
      Extract structured data from MULTIPLE training day blocks.

      Rules:
      - Process each block independently
      - Do NOT merge blocks
      - Preserve block_id for each block
      - Extract ONLY what is explicitly written
      - Missing values → null
      - Do NOT convert units
      - Do NOT infer RPE from RIR
      - Keep weight as raw string
      - Output valid JSON only

      Return JSON in this format:
      {
        "blocks": [
          {
            "block_id": 1,
            "day_label": "Day 1 or null",
            "exercises": [
              {
                "name": "Exercise Name",
                "sets": 3,
                "reps": "6–8",
                "weight": {
                  "raw": "60 to 65",
                  "unit": "kg | lbs | null"
                },
                "rir": 2,
                "rpe": null,
                "notes": []
              }
            ]
          }
        ]
      }

      Training day blocks:
      #{blocks_json}
    PROMPT

    call_openai_with_params(
      prompt: prompt,
      system_prompt: 'You are a data extraction engine. Extract only explicitly written data. Process each block independently. Output only valid JSON.',
      temperature: 0.1,
      response_format: { type: 'json_object' }
    )
  end

  # Fast batch extraction with custom prompt
  def extract_training_day_batch_fast(blocks, prompt:)
    blocks_json = blocks.map do |block|
      {
        block_id: block[:block_id],
        raw_text: block[:raw_text]
      }
    end.to_json

    full_prompt = <<~PROMPT
      #{prompt}

      Training day blocks:
      #{blocks_json}

      IMPORTANT: Output ONLY valid JSON. No markdown, no explanations, just JSON.
    PROMPT

    call_openai_with_retry(
      prompt: full_prompt,
      system_prompt: 'You are a data extraction engine. Extract only explicitly written data. Process each block independently. Output ONLY valid JSON - no markdown formatting, no explanations.',
      temperature: 0.1
    )
  end

  def extract_notes_batch(blocks, prompt: nil)
    blocks_json = blocks.map do |block|
      {
        block_id: block[:block_id],
        raw_text: block[:raw_text]
      }
    end.to_json

    if prompt
      full_prompt = <<~PROMPT
        #{prompt}

        Notes blocks:
        #{blocks_json}

        IMPORTANT: Output ONLY valid JSON. No markdown, no explanations, just JSON.
      PROMPT
    else
      full_prompt = <<~PROMPT
        Extract structured data from MULTIPLE notes blocks.

        Rules:
        - Process each block independently
        - Do NOT merge blocks
        - Preserve block_id for each block
        - Do NOT attach notes to exercises yet
        - Determine scope only if explicitly stated
        - If unclear → scope = "unknown"
        - Output ONLY valid JSON

        Return JSON in this format:
        {
          "blocks": [
            {
              "block_id": 1,
              "scope": "exercise | day | global | unknown",
              "applies_to": ["Exercise Name"],
              "notes": ["Note text"]
            }
          ]
        }

        Notes blocks:
        #{blocks_json}

        IMPORTANT: Output ONLY valid JSON. No markdown, no explanations, just JSON.
      PROMPT
    end

    call_openai_with_retry(
      prompt: full_prompt,
      system_prompt: 'You are a data extraction engine. Extract only explicitly written data. Process each block independently. Output ONLY valid JSON - no markdown formatting, no explanations.',
      temperature: 0.1
    )
  end

  def call_openai_with_params(prompt:, system_prompt: nil, temperature: 0.3, response_format: nil)
    uri = URI(API_URL)
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = true
    http.read_timeout = 120
    http.open_timeout = 10

    request = Net::HTTP::Post.new(uri.path)
    request['Authorization'] = "Bearer #{@api_key}"
    request['Content-Type'] = 'application/json'

    messages = []
    messages << { role: 'system', content: system_prompt } if system_prompt
    messages << { role: 'user', content: prompt }

    body = {
      model: 'gpt-4o-mini',
      messages: messages,
      temperature: temperature
    }
    body[:response_format] = response_format if response_format

    request.body = body.to_json
    
    Rails.logger.info "Calling OpenAI API (temperature: #{temperature}, response_format: #{response_format})"
    start_time = Time.current
    
    begin
      response = http.request(request)
      elapsed = Time.current - start_time
      Rails.logger.info "OpenAI API response received in #{elapsed.round(2)}s: #{response.code}"

      if response.code == '200'
        JSON.parse(response.body)
      else
        Rails.logger.error "OpenAI API error: #{response.code} - #{response.body}"
        raise "OpenAI API error: #{response.body}"
      end
    rescue Net::ReadTimeout => e
      Rails.logger.error "OpenAI API timeout: #{e.message}"
      raise "OpenAI API request timed out: #{e.message}"
    rescue Net::OpenTimeout => e
      Rails.logger.error "OpenAI API connection timeout: #{e.message}"
      raise "Could not connect to OpenAI API: #{e.message}"
    rescue => e
      Rails.logger.error "OpenAI API error: #{e.class} - #{e.message}"
      Rails.logger.error e.backtrace.join("\n")
      raise "OpenAI API error: #{e.message}"
    end
  end

  # New method: call OpenAI without response_format, parse JSON manually with retry
  def call_openai_with_retry(prompt:, system_prompt: nil, temperature: 0.3, max_retries: 1)
    uri = URI(API_URL)
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = true
    http.read_timeout = 120
    http.open_timeout = 10

    request = Net::HTTP::Post.new(uri.path)
    request['Authorization'] = "Bearer #{@api_key}"
    request['Content-Type'] = 'application/json'

    messages = []
    messages << { role: 'system', content: system_prompt } if system_prompt
    messages << { role: 'user', content: prompt }

    body = {
      model: 'gpt-4o-mini',
      messages: messages,
      temperature: temperature
    }
    # NO response_format - faster decoding

    request.body = body.to_json
    
    Rails.logger.info "Calling OpenAI API (temperature: #{temperature}, no response_format - manual JSON parsing)"
    start_time = Time.current
    
    retries = 0
    begin
      response = http.request(request)
      elapsed = Time.current - start_time
      Rails.logger.info "OpenAI API response received in #{elapsed.round(2)}s: #{response.code}"

      if response.code == '200'
        response_body = JSON.parse(response.body)
        content = response_body.dig('choices', 0, 'message', 'content')
        
        # Try to extract JSON from response
        parsed = extract_json_from_response(content)
        
        if parsed.nil? && retries < max_retries
          retries += 1
          Rails.logger.warn "Failed to parse JSON on attempt #{retries}, retrying..."
          raise "JSON parse failed, retrying..."
        end
        
        parsed
      else
        Rails.logger.error "OpenAI API error: #{response.code} - #{response.body}"
        raise "OpenAI API error: #{response.body}"
      end
    rescue Net::ReadTimeout => e
      Rails.logger.error "OpenAI API timeout: #{e.message}"
      raise "OpenAI API request timed out: #{e.message}"
    rescue Net::OpenTimeout => e
      Rails.logger.error "OpenAI API connection timeout: #{e.message}"
      raise "Could not connect to OpenAI API: #{e.message}"
    rescue => e
      if retries < max_retries && e.message.include?("JSON parse")
        retries += 1
        Rails.logger.warn "Retrying API call (attempt #{retries + 1})"
        sleep(0.5) # Brief delay before retry
        retry
      else
        Rails.logger.error "OpenAI API error: #{e.class} - #{e.message}"
        Rails.logger.error e.backtrace.join("\n")
        raise "OpenAI API error: #{e.message}"
      end
    end
  end

  def extract_json_from_response(content)
    return nil if content.blank?

    # Try to find JSON object in response
    json_match = content.match(/\{[\s\S]*\}/)
    return JSON.parse(json_match[0]) if json_match

    # Try parsing the whole content
    JSON.parse(content)
  rescue JSON::ParserError => e
    Rails.logger.error "Failed to extract JSON from response: #{e.message}"
    Rails.logger.error "Response content preview: #{content[0..200]}"
    nil
  end
end

