module Admin
  # The admin is for the site owner, so it is in Chinese and is never cached or indexed.
  #
  # Sign-in: a single admin token (ADMIN_TOKEN in .env, or credentials admin.token; ADMIN_PASSWORD
  # from older setups also works) typed on
  # /admin/login. The browser keeps an encrypted cookie for 30 days; changing the token signs
  # every browser out. With no token configured the admin answers 404.
  class BaseController < ActionController::Base
    layout "admin"
    protect_from_forgery with: :exception
    before_action :authenticate!
    before_action :no_cache
    around_action { |_, action| I18n.with_locale(:zh, &action) }
    helper_method :split_words

    private

    def authenticate!
      return head(:not_found) unless self.class.admin_token
      return if signed_in?
      session_return_to = request.get? ? request.fullpath : admin_root_path
      redirect_to admin_login_path(return_to: session_return_to)
    end

    def signed_in?
      cookies.encrypted[:gc_admin] == self.class.token_fingerprint
    end
    helper_method :signed_in?

    def self.admin_token
      ENV["ADMIN_TOKEN"].presence || Rails.application.credentials.dig(:admin, :token).presence ||
        ENV["ADMIN_PASSWORD"].presence # older setups: the former basic-auth password works as the token
    end

    # Stored in the cookie instead of the token itself.
    def self.token_fingerprint
      OpenSSL::HMAC.hexdigest("SHA256", Rails.application.secret_key_base, "admin:#{admin_token}")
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
