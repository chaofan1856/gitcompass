atom_feed(root_url: trending_url(period: @period), language: SiteLocales::HREFLANG[I18n.locale.to_s]) do |feed|
  feed.title("GitCompass — #{t("trending.title_#{@period}")}")
  feed.updated(@entries.first&.snapshot_on&.to_time || Time.current)
  @entries.each do |e|
    r = e.repository
    feed.entry(r, url: repo_url(owner: r.owner, name: r.name), id: "tag:gitcompass,#{e.snapshot_on}:#{@period}/#{r.id}",
               published: e.snapshot_on.to_time, updated: e.snapshot_on.to_time) do |entry|
      entry.title("##{e.rank} #{r.full_name} (+#{e.value} ★)")
      entry.content("#{r.tagline} — ★ #{r.stars}, #{t('repo.score')} #{r.score}", type: "text")
      entry.author { |a| a.name(r.owner) }
    end
  end
end
