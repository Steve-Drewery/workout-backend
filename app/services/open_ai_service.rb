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

  def process_workout_plan_file(file_content, filename, file_type, progress_tracker: nil, chat_context: [])
    # Convert file to text
    text_content = extract_text_from_file(file_content, file_type)
    
    # If chat context exists, prepend it to the processing
    if chat_context.any?
      # Add chat context as instructions for processing
      context_summary = chat_context.map { |m| "#{m[:role] || m['role']}: #{m[:content] || m['content']}" }.join("\n")
      text_content = "User Instructions:\n#{context_summary}\n\n---\n\nOriginal Document:\n#{text_content}"
    end
    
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

  # Extract text from file based on file type
  def extract_text_from_file(file_content, file_type)
    case file_type
    when 'application/pdf'
      extract_text_from_pdf(file_content)
    when 'text/plain'
      file_content.force_encoding('UTF-8')
    else
      # Try to extract as text
      file_content.force_encoding('UTF-8')
    end
  end

  # Extract text from PDF using pdf-reader gem
  def extract_text_from_pdf(pdf_content)
    pdf_io = StringIO.new(pdf_content)
    reader = PDF::Reader.new(pdf_io)
    text = ''
    reader.pages.each do |page|
      text += page.text + "\n"
    end
    text
  rescue => e
    Rails.logger.error "Error extracting text from PDF: #{e.message}"
    raise "Failed to extract text from PDF: #{e.message}"
  end

  # Extract text helper (alias for backward compatibility)
  def extract_text(file)
    extract_text_from_file(file, 'application/pdf')
  end

  public

  # Generic OpenAI API call method
  def call_openai_with_params(messages, model: 'gpt-4o-mini', temperature: 0.1, top_p: 0.3, max_tokens: 4000, stream: false)
    uri = URI(API_URL)
    
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = true
    http.read_timeout = 120 # 2 minutes timeout
    http.open_timeout = 30  # 30 seconds connection timeout
    
    request = Net::HTTP::Post.new(uri.path)
    request['Content-Type'] = 'application/json'
    request['Authorization'] = "Bearer #{@api_key}"
    
    body = {
      model: model,
      messages: messages,
      temperature: temperature,
      top_p: top_p,
      max_tokens: max_tokens,
      stream: stream
    }
    
    request.body = body.to_json
    
    response = http.request(request)
    
    if response.code == '200'
      JSON.parse(response.body)
    else
      error_body = JSON.parse(response.body) rescue { error: { message: response.body } }
      Rails.logger.error "OpenAI API error: #{response.code} - #{error_body}"
      raise "OpenAI API error: #{error_body['error']&.[]('message') || response.body}"
    end
  end

  # Call OpenAI with retry logic for JSON parsing
  def call_openai_with_retry(messages, model: 'gpt-4o-mini', temperature: 0.1, top_p: 0.3, max_tokens: 4000, retries: 1)
    response = call_openai_with_params(messages, model: model, temperature: temperature, top_p: top_p, max_tokens: max_tokens)
    
    # Extract content from response
    content = response.dig('choices', 0, 'message', 'content')
    return content if content.present?
    
    raise "No content in OpenAI response"
  rescue JSON::ParserError => e
    if retries > 0
      Rails.logger.warn "JSON parse error, retrying... (#{retries} retries left)"
      sleep 1
      call_openai_with_retry(messages, model: model, temperature: temperature, top_p: top_p, max_tokens: max_tokens, retries: retries - 1)
    else
      Rails.logger.error "JSON parse error after retries: #{e.message}"
      raise "Failed to parse OpenAI response: #{e.message}"
    end
  end

  # Segment document using AI
  def segment_document(text)
    prompt = <<~PROMPT
      You are a document segmentation engine. Split the input text into logical blocks.
      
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
      - If you see "Week 1 Day 1", "Week 1 Day 2", "Week 2 Day 1", etc., each is a SEPARATE block
      - Preserve original wording inside each block
      - Do NOT infer or normalize data
      - Do NOT merge similar blocks
      - Do NOT invent weeks or structure
      - Output valid JSON only
      
      Return an array of blocks in this format:
      [
        {
          "block_id": 1,
          "type": "training_day",
          "raw_text": "verbatim text from document"
        }
      ]
    PROMPT

    messages = [
      { role: 'system', content: 'You are a document segmentation engine. Output JSON only.' },
      { role: 'user', content: "#{prompt}\n\nInput text:\n\n#{text}" }
    ]

    response = call_openai_with_retry(messages, temperature: 0.1, top_p: 0.3)
    
    # Parse JSON from response
    json_match = response.match(/\{[\s\S]*\}|\[[\s\S]*\]/)
    if json_match
      JSON.parse(json_match[0])
    else
      raise "No JSON found in response: #{response}"
    end
  end

  # Extract training day data from a block (single block)
  def extract_training_day(block_text)
    prompt = <<~PROMPT
      Extract exercise data from this training day block.
      
      Rules:
      - Extract ONLY what is explicitly written
      - Missing values → null
      - Do NOT convert units
      - Do NOT infer RPE from RIR
      - Keep weight as raw string
      - Output JSON only
      
      Format:
      {
        "day_label": "Day 1 or null",
        "exercises": [
          {
            "name": "Exercise name",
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
      
      Block text:
      #{block_text}
    PROMPT

    messages = [
      { role: 'system', content: 'Extract exercise data from training day blocks. Output JSON only.' },
      { role: 'user', content: prompt }
    ]

    response = call_openai_with_retry(messages, temperature: 0.1, top_p: 0.3)
    
    # Parse JSON from response
    json_match = response.match(/\{[\s\S]*\}/)
    if json_match
      JSON.parse(json_match[0])
    else
      raise "No JSON found in response: #{response}"
    end
  end

  # Extract notes from a block
  def extract_notes(block_text)
    prompt = <<~PROMPT
      Extract notes from this block.
      
      Rules:
      - Do NOT attach notes to exercises yet
      - Determine scope only if explicitly stated
      - If unclear → scope = "unknown"
      - Output JSON only
      
      Format:
      {
        "scope": "exercise | day | global | unknown",
        "applies_to": ["Exercise Name"],
        "notes": ["Note 1", "Note 2"]
      }
      
      Block text:
      #{block_text}
    PROMPT

    messages = [
      { role: 'system', content: 'Extract notes from blocks. Output JSON only.' },
      { role: 'user', content: prompt }
    ]

    response = call_openai_with_retry(messages, temperature: 0.1, top_p: 0.3)
    
    # Parse JSON from response
    json_match = response.match(/\{[\s\S]*\}/)
    if json_match
      JSON.parse(json_match[0])
    else
      raise "No JSON found in response: #{response}"
    end
  end

  # Batch extract training days (FAST - processes multiple blocks at once)
  def extract_training_day_batch_fast(blocks, prompt_template)
    # Prepare batch input
    batch_input = blocks.map do |block|
      {
        block_id: block[:block_id] || block['block_id'],
        raw_text: (block[:raw_text_snippet] || block['raw_text_snippet'] || block[:raw_text] || block['raw_text'] || '')&.first(2000) # Increased from 500 to 2000
      }
    end

    prompt = <<~PROMPT
      #{prompt_template}
      
      Blocks to process:
      #{batch_input.to_json}
      
      Output format (JSON only):
      {
        "blocks": [
          {
            "block_id": 1,
            "day_label": "Day 1 or null",
            "rows": [...]
          }
        ]
      }
    PROMPT

    messages = [
      { role: 'system', content: 'Extract exercise data from MULTIPLE training day blocks. Process each block independently. Output JSON only.' },
      { role: 'user', content: prompt }
    ]

    start_time = Time.current
    response = call_openai_with_retry(messages, temperature: 0.1, top_p: 0.3, max_tokens: 8000)
    elapsed = Time.current - start_time
    Rails.logger.info "OpenAIService: extract_training_day_batch_fast completed in #{elapsed.round(2)}s for #{blocks.size} blocks"

    # Parse JSON from response
    json_match = response.match(/\{[\s\S]*\}/)
    if json_match
      parsed = JSON.parse(json_match[0])
      { "blocks" => (parsed['blocks'] || []) }  # Return hash with "blocks" key
    else
      Rails.logger.error "No JSON found in batch training day response: #{response[0..500]}"
      { "blocks" => [] }  # Return hash with empty array
    end
  end

  # Batch extract notes (FAST - processes multiple blocks at once)
  def extract_notes_batch(blocks)
    # Prepare batch input
    batch_input = blocks.map do |block|
      {
        block_id: block[:block_id] || block['block_id'],
        raw_text: (block[:raw_text_snippet] || block['raw_text_snippet'] || block[:raw_text] || block['raw_text'] || '')&.first(2000) # Increased from 500 to 2000
      }
    end

    prompt = <<~PROMPT
      Extract notes from MULTIPLE note blocks.
      
      Rules:
      - Process each block independently
      - Preserve block_id
      - Determine scope only if explicitly stated
      - If unclear → scope = "unknown"
      - Do NOT attach notes to exercises yet
      - Output JSON only
      
      Format:
      {
        "blocks": [
          {
            "block_id": 1,
            "scope": "exercise | day | global | unknown",
            "applies_to": ["Exercise Name"],
            "notes": ["Note 1", "Note 2"]
          }
        ]
      }
      
      Blocks to process:
      #{batch_input.to_json}
    PROMPT

    messages = [
      { role: 'system', content: 'Extract notes from MULTIPLE note blocks. Process each block independently. Output JSON only.' },
      { role: 'user', content: prompt }
    ]

    start_time = Time.current
    response = call_openai_with_retry(messages, temperature: 0.1, top_p: 0.3, max_tokens: 4000)
    elapsed = Time.current - start_time
    Rails.logger.info "OpenAIService: extract_notes_batch completed in #{elapsed.round(2)}s for #{blocks.size} blocks"

    # Parse JSON from response
    json_match = response.match(/\{[\s\S]*\}/)
    if json_match
      parsed = JSON.parse(json_match[0])
      { "blocks" => (parsed['blocks'] || []) }  # Return hash with "blocks" key
    else
      Rails.logger.error "No JSON found in batch notes response: #{response[0..500]}"
      { "blocks" => [] }  # Return hash with empty array
    end
  end

  # Chat message (for ChatGPT-like interface)
  def chat_message(messages, user_message, file_text: nil)
    conversation_messages = messages.map do |msg|
      {
        role: msg[:role] || msg['role'],
        content: msg[:content] || msg['content']
      }
    end
  
    conversation_messages << { role: 'user', content: user_message }
  
    system_message = <<~PROMPT
      You are a helpful fitness coach AI assistant. You help users create and manage workout plans.
      Be concise, helpful, and focused on fitness and workout planning.
    PROMPT
  
    # If file text is provided, add it to the system message or first user message
    if file_text.present?
      system_message += "\n\nThe user has uploaded a workout plan file. Here is the content:\n\n#{file_text.first(8000)}"
      system_message += "\n\nYou can analyze this file and provide feedback, suggestions, or answer questions about it."
    end
  
    all_messages = [
      { role: 'system', content: system_message },
      *conversation_messages
    ]
  
    response = call_openai_with_retry(all_messages, temperature: 0.7, top_p: 0.9)
    response
  end
end




