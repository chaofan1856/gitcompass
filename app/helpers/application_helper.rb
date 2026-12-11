module ApplicationHelper
  SITE_NAME = "GitCompass"

  LANG_COLORS = {
    "Python" => "#3572A5", "TypeScript" => "#3178c6", "JavaScript" => "#f1e05a", "Go" => "#00ADD8",
    "Rust" => "#dea584", "Java" => "#b07219", "C++" => "#f34b7d", "C" => "#555555", "C#" => "#178600",
    "Shell" => "#89e051", "Kotlin" => "#A97BFF", "Swift" => "#F05138", "Ruby" => "#701516", "PHP" => "#4F5D95",
    "Dart" => "#00B4AB", "Vue" => "#41b883", "HTML" => "#e34c26", "CSS" => "#563d7c", "Jupyter Notebook" => "#DA5B0B",
    "Zig" => "#ec915c", "Lua" => "#000080", "Scala" => "#c22d40", "Elixir" => "#6e4a7e", "Haskell" => "#5e5086",
    "Svelte" => "#ff3e00", "MDX" => "#fcb32c", "Nix" => "#7e7eff", "Dockerfile" => "#384d54"
  }.freeze

  def lang_color(lang) = LANG_COLORS.fetch(lang.to_s, "#8b949e")

  # 1234 → "1.2k", 3_400_000 → "3.4M" (universal, compact, works in every locale).
  def compact_number(n)
    n = n.to_i
    return n.to_s if n.abs < 1000
    return "#{trim(n / 1000.0)}k" if n.abs < 1_000_000
    "#{trim(n / 1_000_000.0)}M"
  end

  def trim(x) = (x >= 100 ? x.round : x.round(1)).to_s.sub(/\.0\z/, "")

  def delta(n) = n.to_i.positive? ? "+#{number_with_delimiter(n)}" : "0"

  def repo_link_path(repo) = repo_path(owner: repo.owner, name: repo.name)

  def localized_path_for(locale)
    alternate_urls[locale.to_s]
  end

  def score_class(score)
    case score.to_i
    when 85.. then "s-ex"
    when 70...85 then "s-good"
    when 50...70 then "s-fair"
    else "s-low"
    end
  end

  # Inline SVG sparkline: no JavaScript, no chart library, cached with the row.
  def sparkline_svg(values, width: 80, height: 24)
    return "" if values.blank? || values.size < 2
    min, max = values.minmax
    span = [max - min, 1].max
    step = width.to_f / (values.size - 1)
    pts = values.each_with_index.map { |v, i| "#{(i * step).round(1)},#{(height - 2 - (v - min) * (height - 4).to_f / span).round(1)}" }
    tag.svg(width: width, height: height, viewBox: "0 0 #{width} #{height}", class: "spark", "aria-hidden": "true") do
      tag.polyline(points: pts.join(" "), fill: "none", stroke: "currentColor", "stroke-width": 2, "stroke-linejoin": "round")
    end
  end

  # Star history chart with axis labels, rendered on the server as SVG.
  def history_svg(points, width: 640, height: 200)
    return nil if points.size < 2
    days = points.map(&:first)
    vals = points.map(&:last)
    min, max = vals.minmax
    span = [max - min, 1].max
    pad_l, pad_b, pad_t = 48, 22, 10
    w = width - pad_l - 8
    h = height - pad_b - pad_t
    x = ->(i) { pad_l + i * w.to_f / (points.size - 1) }
    y = ->(v) { pad_t + h - (v - min) * h.to_f / span }
    line = vals.each_with_index.map { |v, i| "#{x.(i).round(1)},#{y.(v).round(1)}" }.join(" ")
    area = "#{pad_l},#{pad_t + h} #{line} #{x.(points.size - 1).round(1)},#{pad_t + h}"
    tag.svg(viewBox: "0 0 #{width} #{height}", class: "history", role: "img",
            "aria-label": t("repo.history_aria", from: l(days.first, format: :short), to: l(days.last, format: :short),
                            start: number_with_delimiter(vals.first), finish: number_with_delimiter(vals.last))) do
      safe_join([
        [max, (min + max) / 2, min].map { |v| tag.text(compact_number(v), x: pad_l - 6, y: y.(v) + 4, class: "ax", "text-anchor": "end") },
        tag.line(x1: pad_l, x2: width - 8, y1: pad_t + h, y2: pad_t + h, class: "axl"),
        tag.polygon(points: area, class: "area"),
        tag.polyline(points: line, class: "ln"),
        tag.text(l(days.first, format: :short), x: pad_l, y: height - 4, class: "ax"),
        tag.text(l(days.last, format: :short), x: width - 8, y: height - 4, class: "ax", "text-anchor": "end")
      ].flatten)
    end
  end

  def json_ld(data)
    tag.script(data.to_json.html_safe, type: "application/ld+json") # rubocop:disable Rails/OutputSafety
  end

  def page_title(title = nil)
    title.present? ? "#{title} · #{SITE_NAME}" : "#{SITE_NAME} — #{t('site.tagline')}"
  end

  def breadcrumbs_ld(items)
    { "@context" => "https://schema.org", "@type" => "BreadcrumbList",
      "itemListElement" => items.each_with_index.map { |(name, url), i| { "@type" => "ListItem", "position" => i + 1, "name" => name, "item" => url } } }
  end

  def item_list_ld(repos, name)
    { "@context" => "https://schema.org", "@type" => "ItemList", "name" => name, "numberOfItems" => repos.size,
      "itemListElement" => repos.each_with_index.map { |r, i| { "@type" => "ListItem", "position" => i + 1, "url" => repo_url(owner: r.owner, name: r.name), "name" => r.full_name } } }
  end

  def difficulty_label(d) = d.present? ? t("difficulty.#{d}") : nil
end
