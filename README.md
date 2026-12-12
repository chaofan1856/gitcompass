# GitCompass

A directory of good open-source projects on GitHub, in 10 languages: quality scores,
trending boards, 18 categories with 128 sub-categories, stats and comparisons.

## Run locally

```bash
bin/rails db:prepare
bin/rails gitcompass:bootstrap   # categories, GitHub discovery, first compute
bin/rails server -p 3100         # site
bin/jobs                         # hourly sync, compute and AI summaries
```

## Configuration (environment variables)

| Variable | Purpose |
|---|---|
| `GITHUB_TOKEN` | Higher GitHub API limits and the 30-day star-history backfill |
| `ANTHROPIC_API_KEY` | AI descriptions in 10 languages, plus an AI category pick |
| `ADMIN_PASSWORD` (and optional `ADMIN_USER`, default `admin`) | Sign-in for `/admin`. Without it the admin only opens for local requests in development and returns 404 elsewhere |
| `APP_HOST` | Production host name (default `gitcompass.dev`) |
| `CLOUDFLARE_ZONE_ID`, `CLOUDFLARE_API_TOKEN` | Purge the CDN after data changes |

## Categories

- The taxonomy lives in `config/data/categories/*.yml`, one top-level category per file:
  names in the 10 site languages, plus GitHub topics, keywords and strong signals used for
  automatic classification. Load it with `bin/rails gitcompass:categories`.
- `config/data/category_overrides.yml` pins the primary category of well-known projects
  that the rules place badly.
- Projects are re-classified on every hourly compute (`Pipeline::Categorizer`).

## Admin (`/admin`)

Everything stored can be maintained by hand:

- **Categories**: names, icon, order, parent, and the matching rules; create, delete,
  export as YAML. A category changed here is no longer overwritten by the YAML files.
- **Projects**: set the primary and extra categories (this locks the project against
  automatic re-classification), hide a project, override the star-spam decision, edit the
  description in every language (the AI never overwrites edited text), add a project by
  name.
- Scores, rankings and statistics are computed from GitHub data and follow these edits on
  the next compute (or immediately via "立即重新计算").
