namespace :gitcompass do
  desc "Load the category taxonomy from config/data/categories/*.yml"
  task categories: :environment do
    Seeds::Categories.load!
    puts "categories: #{Category.count}"
  end

  desc "Load the open-source alternatives directory from config/data/alternatives.yml"
  task alternatives: :environment do
    puts "products: #{Seeds::Alternatives.load!}"
    puts "links: #{Pipeline::AlternativesMatcher.new.run}"
  end

  desc "First run: categories, discovery, optional backfill and AI summaries, then compute"
  task bootstrap: :environment do
    Seeds::Categories.load!
    Seeds::Alternatives.load!
    n = Github::Discovery.new(min_stars: ENV.fetch("MIN_STARS", 1000).to_i).run
    puts "discovered #{n}"
    Github::StarHistoryBackfill.new.run(limit: ENV.fetch("BACKFILL_LIMIT", 1500).to_i) if ENV["GITHUB_TOKEN"].present?
    ComputeJob.perform_now
    puts "computed: #{Repository.count} repositories, #{RankingEntry.count} ranking rows"
  end

  desc "Recompute rollups, scores, rankings and stats from stored data"
  task compute: :environment do
    ComputeJob.perform_now
  end
end
