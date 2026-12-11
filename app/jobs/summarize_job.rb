# Generates the ten-language summaries for repositories that lack them.
class SummarizeJob < ApplicationJob
  queue_as :ai
  limits_concurrency to: 1, key: "summarize", duration: 3.hours

  def perform(limit: 200)
    return unless Ai::Summarizer.available?
    done = Ai::Summarizer.new.run(limit: limit)
    Pipeline::CacheVersion.bump!(tags: ["repos"]) if done.positive?
  end
end
