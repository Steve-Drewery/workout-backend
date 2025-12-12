# Security event logging
# Log security-relevant events for monitoring and auditing

module SecurityLogger
  def self.log_auth_failure(reason, request = nil)
    log_data = {
      event: 'auth_failure',
      reason: reason,
      timestamp: Time.current.iso8601,
      ip: request&.remote_ip,
      user_agent: request&.user_agent
    }
    
    Rails.logger.warn("[SECURITY] Authentication failure: #{log_data.to_json}")
  end

  def self.log_auth_success(user_id, request = nil)
    log_data = {
      event: 'auth_success',
      user_id: user_id,
      timestamp: Time.current.iso8601,
      ip: request&.remote_ip
    }
    
    Rails.logger.info("[SECURITY] Authentication success: #{log_data.to_json}")
  end

  def self.log_rate_limit_hit(identifier, request = nil)
    log_data = {
      event: 'rate_limit_hit',
      identifier: identifier,
      timestamp: Time.current.iso8601,
      ip: request&.remote_ip,
      path: request&.path
    }
    
    Rails.logger.warn("[SECURITY] Rate limit exceeded: #{log_data.to_json}")
  end

  def self.log_authorization_failure(user_id, resource, action, request = nil)
    log_data = {
      event: 'authorization_failure',
      user_id: user_id,
      resource: resource,
      action: action,
      timestamp: Time.current.iso8601,
      ip: request&.remote_ip,
      path: request&.path
    }
    
    Rails.logger.warn("[SECURITY] Authorization failure: #{log_data.to_json}")
  end

  def self.log_suspicious_activity(description, request = nil, additional_data = {})
    log_data = {
      event: 'suspicious_activity',
      description: description,
      timestamp: Time.current.iso8601,
      ip: request&.remote_ip,
      path: request&.path,
      user_agent: request&.user_agent
    }.merge(additional_data)
    
    Rails.logger.warn("[SECURITY] Suspicious activity detected: #{log_data.to_json}")
  end
end


