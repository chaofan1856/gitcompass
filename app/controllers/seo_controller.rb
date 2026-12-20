class SeoController < ApplicationController
  SITEMAP_REPOS = 45_000

  def robots
    cache_page(edge: 1.day, browser: 1.day)
    return if performed?
    render plain: <<~TXT
      # Search engines and AI assistants are welcome to index and cite this site.
      User-agent: *
      Allow: /
      Disallow: /search
      #{SiteLocales::PREFIXED.map { "Disallow: /#{_1}/search" }.join("\n")}
      Disallow: /admin

      # AI crawlers (answer engines): explicitly allowed.
      User-agent: GPTBot
      User-agent: OAI-SearchBot
      User-agent: ChatGPT-User
      User-agent: ClaudeBot
      User-agent: Claude-SearchBot
      User-agent: Claude-User
      User-agent: PerplexityBot
      User-agent: Google-Extended
      User-agent: Applebot-Extended
      Allow: /
      Disallow: /search
      Disallow: /admin

      # SEO tools: welcome, at a gentle pace.
      User-agent: AhrefsBot
      User-agent: SemrushBot
      User-agent: MJ12bot
      User-agent: DotBot
      User-agent: BLEXBot
      User-agent: DataForSeoBot
      User-agent: serpstatbot
      Crawl-delay: 10
      Disallow: /search
      Disallow: /compare
      Disallow: /admin

      # Crawlers that send no visitors.
      User-agent: Bytespider
      User-agent: ImagesiftBot
      User-agent: Barkrowler
      Disallow: /

      Sitemap: #{sitemap_index_url}
    TXT
  end

  # https://llmstxt.org — a map of the site for language models.
  def llms
    cache_page(edge: 1.day, browser: 1.hour)
    return if performed?
    roots = Category.cached_roots
    stats = { repos: Repository.listed.count, updated: Repository.maximum(:synced_at) }
    body = +"# GitCompass\n\n"
    body << "> GitCompass is a directory of open-source projects on GitHub. It tracks #{stats[:repos]} repositories, " \
            "ranks them by star growth (day, week, month) and gives every project a published 0–100 quality score " \
            "(momentum, maintenance, community, documentation, reliability). Data comes from the public GitHub API and " \
            "is refreshed hourly (last update: #{stats[:updated]&.utc&.iso8601}). Available in 10 languages.\n\n"
    body << "Each project page has a Markdown version: append `.md` to /r/{owner}/{repo} (for example #{repo_url(owner: 'torvalds', name: 'linux', locale: nil)}.md).\n\n"
    body << "## Rankings\n\n"
    %w[day week month].each { |p| body << "- [Trending (#{p})](#{trending_url(period: p, locale: nil)}): repositories ranked by stars gained in the last #{p}\n" }
    body << "- [How the score and rankings work](#{ranking_method_url(locale: nil)})\n"
    body << "- [Ecosystem statistics](#{stats_url(locale: nil)}) ([Markdown](#{stats_url(locale: nil, format: :md)})): projects, stars and weekly growth per category, language, license and creation year\n"
    body << "- Compare projects side by side: #{compare_url(locale: nil)}?r=owner/repo,owner/repo\n"
    body << "- Embeddable star-history chart: #{root_url(locale: nil).chomp('/')}/chart/{owner}/{repo}.svg\n\n## Categories\n\n"
    roots.each do |c|
      body << "- [#{c.name(:en)}](#{category_url(c, locale: nil)}): #{c.repos_count} projects"
      body << " — #{c.children.map { _1.name(:en) }.join(', ')}" if c.children.any?
      body << "\n"
    end
    body << "\n## Open-source alternatives\n\n"
    body << "- [Directory](#{alternatives_url(locale: nil)}): free, open-source replacements for popular commercial software\n"
    Product.listed.order(:position).each { |pr| body << "- [Alternatives to #{pr.name}](#{alternative_url(pr, locale: nil)}): #{pr.repos_count} projects\n" }
    body << "\n## Optional\n\n- [Full list of top projects with summaries](#{llms_full_url})\n"
    body << "- Languages: " + SiteLocales::ALL.map { |l| "[#{SiteLocales::NATIVE[l]}](#{root_url(locale: l == 'en' ? nil : l)})" }.join(", ") + "\n"
    render plain: body, content_type: "text/markdown"
  end

  def llms_full
    cache_page(edge: 1.day, browser: 1.hour)
    return if performed?
    body = Rails.cache.fetch(["llms_full", data_version], expires_in: 1.day) do
      out = +"# GitCompass — top open-source projects by category\n\n"
      out << "Data as of #{Date.current.iso8601}. Score = GitCompass quality score (0–100). Stars = GitHub stars.\n\n"
      Category.cached_roots.each do |c|
        repos = Repository.listed.in_categories(c.subtree_ids).order(score: :desc).includes(:translations).limit(15)
        next if repos.empty?
        out << "## #{c.name(:en)}\n\n"
        repos.each do |r|
          out << "- [#{r.full_name}](#{repo_url(owner: r.owner, name: r.name, locale: nil)}) — #{r.tagline(:en)} " \
                 "(score #{r.score}, #{r.stars} stars, #{r.language || 'n/a'}, #{r.license || 'no license'})\n"
        end
        out << "\n"
      end
      out
    end
    render plain: body, content_type: "text/markdown"
  end

  def sitemap_index
    cache_page(edge: 1.day, browser: 1.hour)
    return if performed?
    @locales = SiteLocales::ALL
    render formats: :xml
  end

  def sitemap
    loc = params[:locale]
    cache_page(edge: 1.day, browser: 1.hour, etag: ["sitemap", loc])
    return if performed?
    xml = Rails.cache.fetch(["sitemap", loc, data_version], expires_in: 1.day) do
      I18n.with_locale(loc) { build_sitemap(loc == "en" ? nil : loc) }
    end
    render xml: xml
  end

  private

  def build_sitemap(prefix)
    urls = [[root_url(locale: prefix), "hourly", "1.0"], [categories_url(locale: prefix), "daily", "0.8"],
            [ranking_method_url(locale: prefix), "monthly", "0.4"], [about_url(locale: prefix), "monthly", "0.3"], [advertise_url(locale: prefix), "monthly", "0.3"],
            [stats_url(locale: prefix), "daily", "0.7"]]
    %w[day week month].each { |p| urls << [trending_url(period: p, locale: prefix), "hourly", "0.9"] }
    urls << [trending_archive_url(locale: prefix), "monthly", "0.7"]
    MonthlyArchive.months.each do |m|
      urls << [trending_month_url(month: m.strftime("%Y-%m"), locale: prefix), m.end_of_month < Date.current ? "yearly" : "daily", "0.7"]
    end
    Category.where("repos_count > 0").find_each { |c| urls << [category_url(c, locale: prefix), "daily", "0.8"] }
    urls << [alternatives_url(locale: prefix), "daily", "0.8"]
    Product.listed.find_each { |pr| urls << [alternative_url(pr, locale: prefix), "weekly", "0.8"] }
    repos = Repository.listed
    # A project page in another language is listed only once it has a description in
    # that language; without one it is the English text again, and stays noindex.
    repos = repos.where(id: RepoTranslation.where(locale: prefix).where.not(tagline: [nil, ""]).select(:repository_id)) if prefix
    repos.order(score: :desc).limit(SITEMAP_REPOS).pluck(:owner, :name, :updated_at).each do |o, n, at|
      urls << [repo_url(owner: o, name: n, locale: prefix), "weekly", "0.6", at]
    end
    out = +%(<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n)
    urls.each do |u, freq, pri, at|
      out << "<url><loc>#{ERB::Util.h(u)}</loc>"
      out << "<lastmod>#{at.to_date.iso8601}</lastmod>" if at
      out << "<changefreq>#{freq}</changefreq><priority>#{pri}</priority></url>\n"
    end
    out << "</urlset>\n"
  end
end
