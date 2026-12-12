module Admin
  # The admin is for the site owner, so it is in Chinese and is never cached or indexed.
  #
  # Sign-in: HTTP basic auth with ADMIN_USER (default "admin") and ADMIN_PASSWORD, or
  # credentials admin.password. With no password configured it is open only to local
  # requests in development and answers 404 everywhere else.
  class BaseController < ActionController::Base
    layout "admin"
    protect_from_forgery with: :exception
    before_action :authenticate!
    before_action :no_cache
    around_action { |_, action| I18n.with_locale(:zh, &action) }
    helper_method :split_words

    private

    def authenticate!
      password = ENV["ADMIN_PASSWORD"].presence || Rails.application.credentials.dig(:admin, :password).presence
      if password
        user = ENV.fetch("ADMIN_USER", "admin")
        authenticate_or_request_with_http_basic("GitCompass admin") do |u, p|
          ActiveSupport::SecurityUtils.secure_compare(u, user) & ActiveSupport::SecurityUtils.secure_compare(p, password)
        end
      elsif !(Rails.env.development? && request.local?)
        head :not_found
      end
    end

    def no_cache
      response.headers["Cache-Control"] = "no-store"
      response.headers["X-Robots-Tag"] = "noindex, nofollow"
    end

    # Public pages pick the change up on their next request (and the CDN is purged).
    def refresh_public_pages!
      Pipeline::CacheVersion.bump!(tags: ["all"])
    end

    def recompute_later!
      ComputeJob.perform_later
    end

    # "a, b\nc" -> ["a", "b", "c"]
    def split_words(text)
      text.to_s.split(/[,\n，、]/).map { _1.strip.downcase }.reject(&:empty?).uniq
    end
  end
end
