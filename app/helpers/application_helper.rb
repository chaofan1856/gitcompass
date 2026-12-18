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

  # "December 2026" / "2026 年 12 月", for the monthly leaderboards.
  def month_label(date)
    # Standalone (nominative) names where the language has them, e.g. Russian "декабрь".
    names = I18n.t("date.standalone_month_names", default: nil) || I18n.t("date.month_names")
    t("archive.month", year: date.year, m: date.month, name: names[date.month].to_s)
  end

  def item_list_ld(repos, name)
    { "@context" => "https://schema.org", "@type" => "ItemList", "name" => name, "numberOfItems" => repos.size,
      "itemListElement" => repos.each_with_index.map { |r, i| { "@type" => "ListItem", "position" => i + 1, "url" => repo_url(owner: r.owner, name: r.name), "name" => r.full_name } } }
  end

  def difficulty_label(d) = d.present? ? t("difficulty.#{d}") : nil

  # Vertical column chart for a small categorical series, e.g. projects per year.
  def columns_svg(pairs, label:, width: 560, height: 180)
    return nil if pairs.empty?
    max = [pairs.map(&:last).max, 1].max
    pad_b, pad_t = 20, 16
    h = height - pad_b - pad_t
    step = width.to_f / pairs.size
    bw = [step * 0.72, 2].max
    every = (pairs.size / 8.0).ceil
    tag.svg(viewBox: "0 0 #{width} #{height}", class: "cols-chart", role: "img", "aria-label": label) do
      safe_join(pairs.each_with_index.flat_map do |(k, v), i|
        bh = (v * h.to_f / max).round(1)
        x = (i * step + (step - bw) / 2).round(1)
        parts = [tag.rect(x: x, y: pad_t + h - bh, width: bw.round(1), height: bh, rx: 2) { tag.title("#{k}: #{number_with_delimiter(v)}") }]
        parts << tag.text(k, x: (x + bw / 2).round(1), y: height - 5, class: "ax", "text-anchor": "middle") if i % every == 0 || i == pairs.size - 1
        parts << tag.text(compact_number(v), x: (x + bw / 2).round(1), y: pad_t + h - bh - 4, class: "ax", "text-anchor": "middle") if v == max
        parts
      end)
    end
  end

  # Stars gained since the start of the common window, one line per project, so
  # projects of very different sizes stay comparable.
  def gains_svg(series, width: 720, height: 240)
    series = series.select { |_, _, pts| pts.size >= 2 }
    return nil if series.empty?
    start = series.map { |_, _, pts| pts.first.first }.max
    lines = series.map do |name, color, pts|
      pts = pts.select { |d, _| d >= start }
      base = pts.first&.last.to_i
      [name, color, pts.map { |d, v| [d, v - base] }]
    end
    lines.select! { |_, _, pts| pts.size >= 2 }
    return nil if lines.empty?
    days = lines.flat_map { |_, _, pts| pts.map(&:first) }.uniq.sort
    return nil if days.size < 2
    max = [lines.flat_map { |_, _, pts| pts.map(&:last) }.max, 1].max
    pad_l, pad_b, pad_t, pad_r = 52, 22, 10, 8
    w = width - pad_l - pad_r
    h = height - pad_b - pad_t
    span = (days.last - days.first).to_f
    x = ->(d) { (pad_l + (d - days.first) * w / span).round(1) }
    y = ->(v) { (pad_t + h - v * h.to_f / max).round(1) }
    tag.svg(viewBox: "0 0 #{width} #{height}", class: "history multi", role: "img",
            "aria-label": lines.map { |n, _, pts| "#{n} +#{number_with_delimiter(pts.last.last)}" }.join(", ")) do
      safe_join([
        [max, max / 2, 0].map { |v| tag.text("+#{compact_number(v)}", x: pad_l - 6, y: y.(v) + 4, class: "ax", "text-anchor": "end") },
        tag.line(x1: pad_l, x2: width - pad_r, y1: pad_t + h, y2: pad_t + h, class: "axl"),
        lines.map { |name, color, pts| tag.polyline(points: pts.map { |d, v| "#{x.(d)},#{y.(v)}" }.join(" "), stroke: color, class: "ln") { tag.title(name) } },
        tag.text(l(days.first, format: :short), x: pad_l, y: height - 4, class: "ax"),
        tag.text(l(days.last, format: :short), x: width - pad_r, y: height - 4, class: "ax", "text-anchor": "end")
      ].flatten)
    end
  end

  # /compare?r=a/b,c/d with readable separators (url_for would escape "/" and ",").
  def compare_href(names)
    names = Array(names).sort_by(&:downcase)
    names.empty? ? compare_path : "#{compare_path}?r=#{names.map { ERB::Util.url_encode(_1).gsub('%2F', '/') }.join(',')}"
  end
end
