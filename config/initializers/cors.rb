# Be sure to restart your server when you modify this file.

# Avoid CORS issues when API is called from the frontend app.
# Handle Cross-Origin Resource Sharing (CORS) in order to accept cross-origin Ajax requests.

# Read more: https://github.com/cyu/rack-cors

Rails.application.config.middleware.insert_before 0, Rack::Cors do
  allow do
    # Allow multiple origins for production
    frontend_urls = [ENV.fetch("FRONTEND_URL", "http://localhost:3000")]
    if ENV["NETLIFY_URL"].present?
      frontend_urls += ENV["NETLIFY_URL"].split(",").map(&:strip).reject(&:empty?)
    end
    
    origins(*frontend_urls.compact.uniq)

    resource "*",
      headers: :any,
      methods: [:get, :post, :put, :patch, :delete, :options, :head],
      credentials: true,
      max_age: 86400  # Cache preflight requests for 24 hours
  end
end
