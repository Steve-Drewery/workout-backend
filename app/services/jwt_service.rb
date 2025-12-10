class JwtService
  SECRET_KEY = begin
    key = Rails.application.credentials.secret_key_base || ENV['SECRET_KEY_BASE']
    if key.blank?
      if Rails.env.production?
        raise 'SECRET_KEY_BASE must be set in production environment'
      else
        # Only allow fallback in development/test
        Rails.logger.warn 'Using insecure fallback SECRET_KEY_BASE. Set SECRET_KEY_BASE in production!'
        'fallback_secret_key_change_in_production'
      end
    else
      key
    end
  end

  def self.encode(payload, exp = 24.hours.from_now)
    payload[:exp] = exp.to_i
    JWT.encode(payload, SECRET_KEY, 'HS256')
  end

  def self.decode(token)
    decoded = JWT.decode(token, SECRET_KEY, true, { algorithm: 'HS256' })[0]
    HashWithIndifferentAccess.new(decoded)
  rescue JWT::ExpiredSignature => e
    Rails.logger.warn "JWT token expired: #{e.message}"
    nil
  rescue JWT::DecodeError => e
    Rails.logger.warn "JWT token decode error: #{e.message}"
    nil
  end
end





