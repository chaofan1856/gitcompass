Rails.application.routes.draw do
  get "up" => "rails/health#show", as: :rails_health_check

  # Machine-readable entry points (not localised).
  get "robots.txt" => "seo#robots", format: false, as: :robots
  get "llms.txt" => "seo#llms", format: false, as: :llms
  get "llms-full.txt" => "seo#llms_full", format: false, as: :llms_full
  get "sitemap.xml" => "seo#sitemap_index", format: false, as: :sitemap_index
  get "sitemaps/:locale.xml" => "seo#sitemap", as: :sitemap, format: false,
      constraints: { locale: /#{SiteLocales::ALL.map { Regexp.escape(_1) }.join('|')}/ }
  get "badge/:owner/:name.svg" => "badges#show", as: :badge, format: false,
      constraints: { owner: /[^\/]+/, name: /[^\/]+?/ }
  get "chart/:owner/:name.svg" => "charts#show", as: :chart, format: false,
      constraints: { owner: /[^\/]+/, name: /[^\/]+?/ }

  # Sponsored links: counts the click, then redirects (never cached, not indexed).
  get "go/ad/:id" => "ads#click", as: :ad_click, constraints: { id: /\d+/ }

  # Manual maintenance of every piece of stored data (HTTP basic auth, never cached).
  namespace :admin do
    root "dashboard#index"
    get "login" => "sessions#new", as: :login
    post "login" => "sessions#create"
    delete "logout" => "sessions#destroy", as: :logout
    post "recompute" => "dashboard#recompute", as: :recompute
    resources :categories, except: %i[show] do
      get :export, on: :collection
    end
    resources :ads, except: %i[show] do
      patch :contact, on: :collection
    end
    resources :products, except: %i[show]
    resources :product_groups, only: %i[edit update]
    resources :repositories, only: %i[index create edit update], constraints: { id: %r{[^/]+(?:/[^/]+)?} } do
      member do
        patch :categories
        post :unlock
        patch :translations
        post :reset_translations
      end
    end
  end

  scope "(:locale)", locale: /#{SiteLocales::PREFIXED.map { Regexp.escape(_1) }.join('|')}/ do
    root "home#index"
    get "trending(/:period)" => "trending#index", as: :trending, constraints: { period: /day|week|month/ }
    get "trending/archive" => "archives#index", as: :trending_archive
    get "trending/:month" => "archives#show", as: :trending_month, constraints: { month: /\d{4}-\d{2}/ }
    get "trending/:period/feed.xml" => "trending#feed", as: :trending_feed, format: false,
        constraints: { period: /day|week|month/ }
    get "categories" => "categories#index", as: :categories
    get "c/:slug" => "categories#show", as: :category
    get "alternatives" => "alternatives#index", as: :alternatives
    get "alternatives/:slug" => "alternatives#show", as: :alternative
    get "r/:owner/:name" => "repositories#show", as: :repo,
        constraints: { owner: /[^\/]+/, name: /[^\/]+?/, format: /md/ }
    get "search" => "search#index", as: :search
    get "stats" => "stats#index", as: :stats, constraints: { format: /md/ }
    get "compare" => "compare#index", as: :compare
    get "about/ranking" => "pages#ranking", as: :ranking_method
    get "about" => "pages#about", as: :about
    get "advertise" => "pages#advertise", as: :advertise
  end
end
