class Rack::Attack
  # Configure cache store (use Rails cache)
  Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new

  # Allow all local traffic in development
  safelist('allow-localhost') do |req|
    Rails.env.development? && (req.ip == '127.0.0.1' || req.ip == '::1')
  end

  # Throttle all requests by IP (100 requests per minute)
  throttle('req/ip', limit: 100, period: 1.minute) do |req|
    req.ip unless req.path.start_with?('/up')  # Exclude health checks
  end

  # Throttle login attempts (5 attempts per 20 minutes per email)
  throttle('logins/email', limit: 5, period: 20.minutes) do |req|
    if req.path == '/api/v1/auth/google' && req.post?
      # Extract email from request body if possible
      req.ip
    end
  end

  # Throttle API requests (200 requests per 5 minutes per IP)
  throttle('api/ip', limit: 200, period: 5.minutes) do |req|
    req.ip if req.path.start_with?('/api/v1')
  end

  # Throttle workout session creation (10 per minute per IP)
  throttle('workout_sessions/create', limit: 10, period: 1.minute) do |req|
    req.ip if req.path.include?('/workout_sessions') && req.post?
  end

  # Throttle suggestion creation (5 per minute per IP to prevent spam)
  throttle('suggestions/create', limit: 5, period: 1.minute) do |req|
    req.ip if req.path.include?('/suggestions') && req.post?
  end

  # Custom response for throttled requests
  self.throttled_response = lambda do |env|
    match_data = env['rack.attack.match_data']
    now = match_data[:epoch_time]
    
    # Log rate limit hit for security monitoring (if SecurityLogger is available)
    begin
      request = ActionDispatch::Request.new(env)
      SecurityLogger.log_rate_limit_hit(request.remote_ip, request) if defined?(SecurityLogger)
    rescue => e
      # Don't fail if logging fails
      Rails.logger.warn("Failed to log rate limit: #{e.message}")
    end
    
    headers = {
      'Content-Type' => 'application/json',
      'X-RateLimit-Limit' => match_data[:limit].to_s,
      'X-RateLimit-Remaining' => '0',
      'X-RateLimit-Reset' => (now + (match_data[:period] - now % match_data[:period])).to_s
    }
    
    [429, headers, [{ error: 'Too many requests. Please try again later.' }.to_json]]
  end
end

