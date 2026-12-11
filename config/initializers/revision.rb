# Identifies the running release. Part of every page ETag, so a deploy (new templates
# or assets) invalidates browser and CDN copies even when the data has not changed.
APP_REVISION = ENV["APP_REVISION"].presence ||
               (File.read(Rails.root.join("REVISION")).strip rescue nil).presence ||
               Time.now.to_i.to_s
