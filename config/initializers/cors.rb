# Be sure to restart your server when you modify this file.

# Avoid CORS issues when API is called from the frontend app.
# Handle Cross-Origin Resource Sharing (CORS) in order to accept cross-origin Ajax requests.

# Read more: https://github.com/cyu/rack-cors

Rails.application.config.middleware.insert_before 0, Rack::Cors do
  allow do
    # Allow multiple origins for production
    # Validate origins to prevent open CORS
    frontend_urls = []
    
    if Rails.env.production?
      # In production, only allow explicitly configured origins
      frontend_urls << ENV["FRONTEND_URL"] if ENV["FRONTEND_URL"].present?
      if ENV["NETLIFY_URL"].present?
        frontend_urls += ENV["NETLIFY_URL"].split(",").map(&:strip).reject(&:empty?)
      end
      
      # Reject if no valid origins configured
      if frontend_urls.empty?
        Rails.logger.error "CORS: No valid frontend URLs configured in production!"
        next
      end
    else
      # In development, allow localhost
      frontend_urls = [ENV.fetch("FRONTEND_URL", "http://localhost:3000")]
    end
    
    # Validate URLs are http/https
    valid_origins = frontend_urls.compact.uniq.select do |url|
      url.match?(/\Ahttps?:\/\//)
    end
    
    origins(*valid_origins)

    resource "*",
      headers: :any,
      methods: [:get, :post, :put, :patch, :delete, :options, :head],
      credentials: true,
      max_age: 86400  # Cache preflight requests for 24 hours
  end
end
