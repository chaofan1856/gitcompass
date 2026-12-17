Mime::Type.register "text/markdown", :md unless Mime::Type.lookup_by_extension(:md)
# Markdown pages are plain text for LLMs: HTML-escaping would turn "&" into "&amp;".
ActionView::Template::Handlers::ERB.escape_ignore_list += ["text/markdown"]
