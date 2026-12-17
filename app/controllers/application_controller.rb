class ApplicationController < ActionController::Base
  # Pages carry no per-visitor state (no sessions, no cookies), which is what lets the
  # CDN cache them whole. CSRF protection has nothing to protect here.
  skip_forgery_protection
  allow_browser versions: :modern, block: -> { } # never block, just a hint for Rails

  around_action :switch_locale
  before_action :reject_null_bytes
  after_action :drop_session_cookie

  helper_method :data_version, :alternate_urls

  private

  def switch_locale(&action)
    locale = request.path_parameters[:locale].to_s
    locale = "en" unless SiteLocales::ALL.include?(locale)
    I18n.with_locale(locale, &action)
  end

  # Postgres refuses strings with NUL in them; such a URL can only be junk, so 404 it
  # instead of letting the query raise.
  def reject_null_bytes
    not_found if request.fullpath.match?(/%00|\0/i)
  end

  # Pages that also exist as Markdown are chosen by the .md suffix alone, never by the
  # Accept header: the CDN keeps one copy per URL.
  def format_from_suffix!
    request.format = params[:format] == "md" ? :md : :html
  end

  def default_url_options
    pinned = Rails.application.routes.default_url_options.slice(:host, :protocol)
    pinned.merge(locale: I18n.locale == :en ? nil : I18n.locale)
  end

  def drop_session_cookie
    request.session_options[:skip] = true
  end

  def data_version = Pipeline::CacheVersion.current

  # Edge-cacheable for every visitor. While the CDN copy is being refreshed in the
  # background, visitors keep getting the previous copy (stale-while-revalidate).
  def cache_page(edge: 10.minutes, browser: 2.minutes, tags: [], etag: nil)
    response.headers["Cache-Tag"] = (["all"] + tags).uniq.join(",")
    browser = 0 if Rails.env.development?
    expires_in browser, public: true, "s-maxage": edge.to_i,
               stale_while_revalidate: 1.hour, stale_if_error: 1.day
    return if Rails.env.development? # templates/assets change without a new revision
    fresh_when(etag: [APP_REVISION, data_version, I18n.locale, etag].compact, public: true)
  end

  # The same page in every language, for hreflang and the language switcher.
  def alternate_urls
    @alternate_urls ||= SiteLocales::ALL.index_with do |loc|
      url_for(request.path_parameters.merge(request.query_parameters.slice("q", "lang", "cat", "new", "r"))
                                      .merge(locale: loc == "en" ? nil : loc, only_path: false))
        .gsub("%2F", "/").gsub("%2C", ",") # keep compare URLs identical to the links we publish
    end
  end

  def not_found
    render "pages/not_found", status: :not_found, formats: :html, content_type: "text/html"
  end
end
