# Self-contained star-history SVG for embedding in READMEs and blogs: inline
# styles only (GitHub's image proxy drops <style> and external CSS).
class StarChartSvg
  THEMES = {
    "dark" => { bg: "#0d1117", fg: "#e6edf3", mut: "#8b949e", line: "#3fb950", grid: "#30363d" },
    "light" => { bg: "#ffffff", fg: "#1f2328", mut: "#656d76", line: "#1a7f37", grid: "#d0d7de" }
  }.freeze
  W, H = 600, 260

  def initialize(repo, points, theme: "light")
    @repo, @points, @c = repo, points, THEMES.fetch(theme, THEMES["light"])
  end

  def to_s
    c = @c
    out = +%(<svg xmlns="http://www.w3.org/2000/svg" width="#{W}" height="#{H}" viewBox="0 0 #{W} #{H}" role="img" aria-label="#{esc(@repo.full_name)} star history">)
    out << %(<title>#{esc(@repo.full_name)}: #{fmt(@repo.stars)} stars</title>)
    out << %(<rect width="#{W}" height="#{H}" rx="8" fill="#{c[:bg]}" stroke="#{c[:grid]}"/>)
    out << text(16, 28, esc(@repo.full_name), c[:fg], 15, weight: 600)
    out << text(W - 16, 28, "★ #{fmt(@repo.stars)}", c[:fg], 15, anchor: "end", weight: 600)
    if @points.size >= 2
      plot(out)
    else
      out << text(W / 2, H / 2 + 10, "Star history is being collected", c[:mut], 13, anchor: "middle")
    end
    out << text(W - 16, H - 10, "GitCompass", c[:mut], 11, anchor: "end")
    out << "</svg>"
  end

  private

  def plot(out)
    c = @c
    days = @points.map(&:first)
    vals = @points.map(&:last)
    min, max = vals.minmax
    span = [max - min, 1].max
    l, t, r, b = 56, 48, 16, 36
    w, h = W - l - r, H - t - b
    x = ->(i) { (l + i * w.to_f / (@points.size - 1)).round(1) }
    y = ->(v) { (t + h - (v - min) * h.to_f / span).round(1) }
    [max, (min + max) / 2, min].each do |v|
      out << %(<line x1="#{l}" x2="#{W - r}" y1="#{y.(v)}" y2="#{y.(v)}" stroke="#{c[:grid]}" stroke-dasharray="3 3"/>)
      out << text(l - 6, y.(v) + 4, compact(v), c[:mut], 11, anchor: "end")
    end
    line = vals.each_with_index.map { |v, i| "#{x.(i)},#{y.(v)}" }.join(" ")
    out << %(<polygon points="#{l},#{t + h} #{line} #{x.(@points.size - 1)},#{t + h}" fill="#{c[:line]}" fill-opacity="0.12"/>)
    out << %(<polyline points="#{line}" fill="none" stroke="#{c[:line]}" stroke-width="2.5" stroke-linejoin="round"/>)
    out << text(l, H - 10, days.first.iso8601, c[:mut], 11)
    gained = vals.last - vals.first
    out << text(W / 2, H - 10, "+#{fmt(gained)} in #{(days.last - days.first).to_i} days", c[:line], 11, anchor: "middle", weight: 600)
  end

  def text(x, y, s, fill, size, anchor: "start", weight: 400)
    %(<text x="#{x}" y="#{y}" fill="#{fill}" font-size="#{size}" font-weight="#{weight}" text-anchor="#{anchor}" font-family="-apple-system,Segoe UI,Helvetica,Arial,sans-serif">#{s}</text>)
  end

  def esc(s) = ERB::Util.html_escape(s.to_s)
  def fmt(n) = n.to_i.to_s.reverse.scan(/\d{1,3}/).join(",").reverse.then { n.to_i.negative? ? "-#{_1}" : _1 }

  def compact(n)
    n = n.to_i
    return n.to_s if n < 1000
    return "#{(n / 1000.0).round(n < 10_000 ? 1 : 0).to_s.sub(/\.0\z/, '')}k" if n < 1_000_000
    "#{(n / 1_000_000.0).round(1).to_s.sub(/\.0\z/, '')}M"
  end
end
