defmodule CinegraphWeb.Router do
  use CinegraphWeb, :router
  use Honeybadger.Plug

  # Clerk auth function plugs (#838): fetch_clerk_user / sync_clerk_user /
  # require_authenticated_clerk_user, etc.
  import CinegraphWeb.Plugs.ClerkAuthPlug

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    # Clerk auth: assigns @current_user when a valid token is present; no-op for
    # anonymous requests (no session cookie set, so public pages stay CDN-cacheable).
    plug :fetch_clerk_user
    plug :sync_clerk_user
    plug :put_root_layout, html: {CinegraphWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    # ETag-based conditional requests for cacheable pages (returns 304 if unchanged)
    plug CinegraphWeb.Plugs.ETagPlug
    # Smart cache headers: CDN caching for detail pages, no-cache for dynamic pages
    plug CinegraphWeb.Plugs.CacheControlPlug
    # SEO: 301 redirects from numeric IDs to canonical slugs
    plug CinegraphWeb.Plugs.SEORedirectPlug
  end

  pipeline :api do
    plug :accepts, ["json"]
    plug CinegraphWeb.Plugs.ApiAuthPlug
  end

  pipeline :graphql_api do
    plug CinegraphWeb.Plugs.GraphQLRequestLimitsPlug, max_batch_size: 10
  end

  pipeline :admin do
    plug :admin_auth
  end

  # Health check routes (no authentication required)
  scope "/health", CinegraphWeb do
    pipe_through :api

    get "/", HealthController, :index
    get "/db", HealthController, :database
    get "/metrics", HealthController, :metrics
  end

  # Root-level shards cover all URL paths. Keep XML outside the HTML/session pipeline.
  scope "/", CinegraphWeb do
    get "/sitemap.xml", SitemapController, :index
    get "/sitemap-:filename", SitemapController, :show
  end

  scope "/", CinegraphWeb do
    pipe_through :browser

    # HomeLive temporarily disabled — its Homepage.snapshot/1 fan-out was
    # exhausting the Repo.Replica pool under bot-driven mount-retry storms.
    # Redirect "/" to "/movies" until the homepage can be optimized.
    get "/", PageController, :redirect_to_movies

    # Marketing manifesto — "Film discovery is broken. Their agenda is not yours."
    # Self-contained page (oatmeal theme, no app layout). See issue #1020.
    get "/manifesto", PageController, :manifesto

    # The logo, colours and type, with downloads (priv/static/images/brand/).
    get "/brand", PageController, :brand

    if Mix.env() != :prod do
      get "/design-preview", DesignPreviewController, :show
      get "/design-preview-v2", DesignPreviewController, :show_v2

      get "/oatmeal-demo", OatmealDemoController, :home
      get "/oatmeal-demo/about", OatmealDemoController, :about
      get "/oatmeal-demo/pricing", OatmealDemoController, :pricing
      get "/oatmeal-demo/404", OatmealDemoController, :error_404

      live_session :v2_design,
        root_layout: {CinegraphWeb.Layouts, :v2_root},
        layout: false,
        on_mount: [{CinegraphWeb.Live.AuthHooks, :assign_auth_user}] do
        live "/people-v2/:slug_or_id", PersonLive.ShowV2, :show
      end
    end

    # ========================================================================
    # MOVIE VIEWING ROUTES
    # ========================================================================
    #
    # Multiple entry points for viewing movies:
    #
    # 1. /movies/:slug (PRIMARY - SEO-friendly canonical URLs)
    #    Example: /movies/fight-club-1999
    #    Purpose: Direct display, optimized for search engines
    #
    # 2. /movies/tmdb/:tmdb_id (SECONDARY - Programmatic access)
    #    Example: /movies/tmdb/550
    #    Purpose: External project integration (eventasaurus, APIs)
    #    Behavior: Lookup by TMDb ID → Auto-fetch if missing → Redirect to slug
    #
    # 3. /movies/imdb/:imdb_id (SECONDARY - Cross-platform compatibility)
    #    Example: /movies/imdb/tt0137523
    #    Purpose: Industry-standard IMDb ID linking
    #    Behavior: Lookup by IMDb ID → TMDb Find → Auto-fetch → Redirect to slug
    #
    # All secondary routes redirect to the canonical slug URL to maintain SEO.
    # ========================================================================

    # Static-segment routes must be declared BEFORE the dynamic /movies/:slug
    # below — Phoenix dispatches in source order, and /movies/:slug would
    # otherwise capture "/movies/legacy", "/movies/discover", etc.
    live "/movies/legacy", MovieLive.Index, :index

    # Retired (#985 → #1038 2c): the v1 tuner is replaced by the tuner embedded in /algorithms/:slug.
    get "/movies/discover", RedirectController, :algorithms

    # TMDb / IMDb ID lookup routes — programmatic redirects to canonical slug.
    live "/movies/tmdb/:tmdb_id", MovieLive.Show, :show_by_tmdb
    live "/movies/imdb/:imdb_id", MovieLive.Show, :show_by_imdb

    # V2 movies — primary discovery + show routes. Uses the v2_root layout
    # (mist palette, Instrument Serif italic). The legacy v1 page lives at
    # /movies/:slug/legacy as the named escape hatch; /movies-v2/* are kept
    # as aliases for open tabs / external V2-pinned links.
    live_session :v2_movies,
      root_layout: {CinegraphWeb.Layouts, :v2_root},
      layout: false,
      on_mount: [{CinegraphWeb.Live.AuthHooks, :assign_auth_user}] do
      live "/movies", MovieLive.IndexV2, :index
      live "/movies/:slug", MovieLive.ShowV2, :show
      live "/movies-v2", MovieLive.IndexV2, :index
      live "/movies-v2/:slug", MovieLive.ShowV2, :show
    end

    # V1 escape hatch (was the prehistoric MovieLive.ShowLegacy slot — retired
    # in #792). 2-segment path, no conflict with /movies/:slug. The MovieLive.Show
    # LiveView's handle_params/3 expects :id_or_slug, so we keep that param name
    # (it accepts both numeric ids and slugs via load_movie_by_id_or_slug/1).
    live "/movies/:id_or_slug/legacy", MovieLive.Show, :show
    live "/movies/:id_or_slug/metrics", MovieMetricsLive.Show, :show

    # ========================================================================
    # PEOPLE VIEWING ROUTES
    # ========================================================================
    #
    # Multiple entry points for viewing people (actors, directors, crew):
    #
    # 1. /people/:slug (PRIMARY - SEO-friendly canonical URLs)
    #    Example: /people/tom-hanks
    #    Purpose: Direct display, optimized for search engines
    #
    # 2. /people/tmdb/:tmdb_id (SECONDARY - Programmatic access)
    #    Example: /people/tmdb/31
    #    Purpose: External project integration
    #    Behavior: Lookup by TMDb ID → Redirect to slug
    #
    # All secondary routes redirect to the canonical slug URL to maintain SEO.
    # ========================================================================

    live "/people/legacy", PersonLive.Index, :index

    live_session :v2_people,
      root_layout: {CinegraphWeb.Layouts, :v2_root},
      layout: false,
      on_mount: [{CinegraphWeb.Live.AuthHooks, :assign_auth_user}] do
      live "/people", PersonLive.IndexV2, :index
      live "/people/:slug_or_id/movies", PersonLive.Movies, :index
      live "/people/:slug_or_id/movies/acting", PersonLive.Movies, :acting
      live "/people/:slug_or_id/movies/directing", PersonLive.Movies, :directing
      live "/people/:slug_or_id", PersonLive.ShowV2, :show
    end

    # TMDb ID lookup route - for external project linking
    live "/people/tmdb/:tmdb_id", PersonLive.Show, :show_by_tmdb

    # V1 escape hatch while the V2 person profile soaks.
    live "/people/:id_or_slug/legacy", PersonLive.Show, :show
    live "/people/:id_or_slug/classic", PersonLive.ShowLegacy, :show

    # Collaboration routes
    live "/collaborations", CollaborationLive.Index, :index
    live "/six-degrees", SixDegreesLive.Index, :index
    live "/directors/:id", DirectorLive.Show, :show

    # ========================================================================
    # CLEAN URL ROUTES - Curated Lists & Awards
    # ========================================================================
    #
    # These routes provide clean, shareable URLs that map to MovieLive.Index
    # with pre-configured filters. Query params still work for additional filtering.
    #
    # Lists:
    #   /lists                    - Browse all curated lists
    #   /lists/:slug              - View movies from a specific list
    #
    # Awards:
    #   /awards                   - Browse all festivals/awards
    #   /awards/:slug             - View movies from a specific festival
    #   /awards/:slug/winners     - Winners only
    #   /awards/:slug/nominees    - Nominees only
    #   /awards/:year             - All awards from a specific year
    # ========================================================================

    # Disparity Explorer
    live "/explore/disparity", DisparityExplorerLive, :index

    # Legacy collection escape hatches while V2 soaks.
    live "/lists/legacy", ListLive.IndexLegacy, :index
    live "/lists/:slug/legacy", ListLive.ShowLegacy, :show
    live "/awards/legacy", AwardsLive.IndexLegacy, :index
    live "/awards/:slug/legacy", AwardsLive.ShowLegacy, :show
    live "/awards/:slug/winners/legacy", AwardsLive.ShowLegacy, :winners
    live "/awards/:slug/nominees/legacy", AwardsLive.ShowLegacy, :nominees

    # V2 collection routes use the same root layout as the V2 movie pages.
    live_session :v2_collections,
      root_layout: {CinegraphWeb.Layouts, :v2_root},
      layout: false,
      on_mount: [{CinegraphWeb.Live.AuthHooks, :assign_auth_user}] do
      live "/now-playing", NowPlayingLive, :index
      live "/lists", ListLive.Index, :index
      live "/lists/:slug", ListLive.Show, :show
      live "/awards", AwardsLive.Index, :index
      live "/awards/:slug", AwardsLive.Show, :show
      live "/awards/:slug/winners", AwardsLive.Show, :winners
      live "/awards/:slug/nominees", AwardsLive.Show, :nominees
      live "/companies", CompanyLive.Index, :index
      live "/companies/:slug_or_id", CompanyLive.Show, :show
      live "/algorithms", AlgorithmsLive.Index, :index
      # /compare must precede /:slug — Phoenix dispatches in source order.
      live "/algorithms/compare", AlgorithmsLive.Compare, :index
      live "/algorithms/:slug", AlgorithmsLive.Show, :show
    end
  end

  # Clerk-backed authentication routes (#838). Clerk renders the auth UI via its
  # frontend components; these routes mount those components + handle redirects.
  scope "/auth", CinegraphWeb.Auth do
    pipe_through :browser

    get "/login", ClerkAuthController, :login
    get "/register", ClerkAuthController, :register
    get "/callback", ClerkAuthController, :callback
    get "/logout", ClerkAuthController, :logout
    post "/logout", ClerkAuthController, :logout
    get "/profile", ClerkAuthController, :profile
  end

  # GraphQL API — read-only, authenticated via Bearer token
  scope "/api" do
    pipe_through [:api, :graphql_api]

    forward "/graphql", Absinthe.Plug,
      schema: CinegraphWeb.Schema,
      analyze_complexity: true,
      max_complexity: 2_500,
      token_limit: 5_000
  end

  if Mix.env() == :dev do
    scope "/api" do
      pipe_through :api

      forward "/graphiql", Absinthe.Plug.GraphiQL,
        schema: CinegraphWeb.Schema,
        interface: :playground
    end
  end

  # Admin dashboard - protected with basic auth
  import Oban.Web.Router

  scope "/admin", CinegraphWeb do
    pipe_through [:browser, :admin]

    # Database metrics reset (protected by admin auth)
    post "/metrics/reset", HealthController, :reset

    # All admin LiveViews share the Catalyst chrome (#880 Phase 0).
    # `:admin_layout` on_mount sets `current_path` so the sidebar can
    # highlight the active nav item across navigations.
    live_session :admin_authenticated,
      root_layout: {CinegraphWeb.Layouts, :admin_root},
      layout: {CinegraphWeb.Layouts, :admin},
      on_mount: [{CinegraphWeb.AdminAuthHooks, :admin_layout}] do
      # Admin home (#880 Phase 0)
      live "/", AdminDashboardLive, :index
      live "/api-credentials", Admin.ApiCredentialsLive, :index

      # Homeostasis dashboard (#723) — replaces the import-era trio
      live "/health", AdminHealthLive.Show, :show

      # Surface-area + freshness + read-through spend (#1108 §10c)
      live "/homeostasis", Admin.HomeostasisLive, :index

      # Shared-Postgres connection health (#1018 Session 5)
      live "/connections", Admin.ConnectionsLive, :index

      # Scheduled jobs (#880 Phase 1) — registry-driven cron table
      live "/scheduled", Admin.ScheduledLive, :index
      live "/scheduled/:id", Admin.ScheduledShowLive, :show

      # Prediction model runs observability (#1065 Session 2)
      live "/predictions/runs", Admin.PredictionsRunsLive, :index

      # Queues + Jobs (#880 Phase 1)
      live "/queues", Admin.QueuesLive, :index
      live "/jobs", Admin.JobsLive, :index

      # Imports — single tabbed page (#880 Phase 4) replaces the trio of
      # /admin/imports, /admin/year-imports, /admin/award-imports.
      # ?tab=tmdb|years|awards selects the active sub-dashboard. The two
      # legacy paths below are redirects kept for backward compatibility.
      live "/imports", Admin.ImportsLive, :index
      live "/year-imports", AdminRedirectLive, :year_imports
      live "/award-imports", AdminRedirectLive, :award_imports

      # Metrics dashboard
      live "/metrics", MetricsLive.Index, :index
      live "/metrics/profile/:name", MetricsLive.Index, :profile

      # Festivals admin (#880 Phase 2) — primary editor for festival_organizations
      live "/festivals", Admin.FestivalsLive.Index, :index

      # Per-domain drift drilldowns (#880 Phase 3) — one generic LiveView,
      # five routes via live_action.
      live "/movies", Admin.DriftDomainLive, :movies
      live "/people", Admin.DriftDomainLive, :people
      live "/ratings", Admin.DriftDomainLive, :ratings
      live "/availability", Admin.DriftDomainLive, :availability
      live "/collaborations", Admin.DriftDomainLive, :collaborations

      # Production companies admin (#880 Phase 3)
      live "/companies", Admin.CompaniesLive, :index

      # Audits index (#880 Phase 3) — registry-driven tabs page
      live "/audits", Admin.AuditsLive, :index

      # /admin/festival-events redirects to /admin/festivals (#880 Phase 4) —
      # the legacy import-config modal lives inside the new festivals editor
      # now. Old route kept for one release cycle as a redirect, then removed.
      live "/festival-events", AdminRedirectLive, :festival_events

      # Lists Manager (Issue #487)
      live "/lists-manager", ListsManagerLive, :index

      # Festival Nomination Audit (Issue #479)
      live "/festival", FestivalAuditLive, :index
      live "/festival/:org_slug", FestivalAuditLive, :organization
      live "/festival/:org_slug/:year", FestivalAuditLive, :ceremony
    end

    # Video Clerk (#1098): shelved behind admin basic auth — an unfinished public
    # mock page whose homepage CTA was driving ~9K/day of crawler traffic into a
    # heavy multi-shelf mount. Kept reachable for dev at /admin/video-clerk; the
    # public /video-clerk route is gone (404). Keeps the page's own v2 chrome
    # rather than the admin dashboard layout.
    live_session :admin_video_clerk,
      root_layout: {CinegraphWeb.Layouts, :v2_root},
      layout: false,
      on_mount: [{CinegraphWeb.Live.AuthHooks, :assign_auth_user}] do
      live "/video-clerk", VideoClerkLive, :show
    end

    # Oban dashboard is a forwarded plug, not a LiveView, so it cannot live
    # inside `live_session`. It keeps its own embedded styling.
    oban_dashboard("/oban")
  end

  # Basic auth for admin routes
  defp admin_auth(conn, _opts) do
    if Application.get_env(:cinegraph, :admin_auth_disabled, false) do
      put_session(conn, :admin_operator, "local-admin")
    else
      username = System.get_env("ADMIN_USERNAME") || "admin"
      password = System.get_env("ADMIN_PASSWORD") || raise "ADMIN_PASSWORD must be set"

      conn = Plug.BasicAuth.basic_auth(conn, username: username, password: password)
      if conn.halted, do: conn, else: put_session(conn, :admin_operator, username)
    end
  end

  # Enable LiveDashboard and Swoosh mailbox preview in development
  if Application.compile_env(:cinegraph, :dev_routes) do
    # If you want to use the LiveDashboard in production, you should put
    # it behind authentication and allow only admins to access it.
    # If your application does not have an admins-only section yet,
    # you can use Plug.BasicAuth to set up some basic authentication
    # as long as you are also using SSL (which you should anyway).
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through :browser

      live_dashboard "/dashboard", metrics: CinegraphWeb.Telemetry
      forward "/mailbox", Plug.Swoosh.MailboxPreview
    end
  end
end
