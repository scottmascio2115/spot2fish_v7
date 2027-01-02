# frozen_string_literal: true

# Route-level safety net, part 2: who may call each route.
#
# The rule is "closed unless listed here". Every routed action of this app that
# is not in PUBLIC must refuse a signed-out request, refuse a member who has
# not agreed to the terms, and (for ADMIN_ONLY) refuse a member who is not an
# admin. spec/routing/route_safety_net_spec.rb enforces it route by route, so
# a new route is covered the moment it is added to config/routes.rb.
#
# Adding an entry to PUBLIC opens an action to the whole internet. Say why.
module RouteAccess
  PUBLIC = {
    # Marketing and legal pages.
    'home#index' => 'landing page with the sign-up and sign-in forms',
    'home#terms_and_conditions' => 'legal page, linked from sign-up',
    'home#privacy_policy' => 'legal page, linked from sign-up',
    'home#email_enroll' => 'unsubscribe form, linked from every email footer',
    'home#email' => 'unsubscribe submit: must work without an account',
    'unsubscribes#show' => 'signed unsubscribe page: the emailed token is the credential; GET never writes',
    'unsubscribes#create' => 'one-click unsubscribe (RFC 8058): the emailed token is the credential',
    'marketing#fishing_spot_finder' => 'SEO landing page',
    'marketing#faq' => 'SEO page',
    'agentic_flows#show' => 'public engineering page',
    'agentic_flows#view' => 'its view-count beacon, same rules as blog#view',
    'blog#index' => 'public engineering blog',
    'blog#path' => 'one learning path through the engineering blog (content/blog/paths.yml)',
    'blog#show' => 'one engineering blog post (Markdown from content/blog)',
    'blog#view' => 'blog view-count beacon from signed-out readers: one count a day, no IP or cookie',
    'career_change#index' => 'the pages Scott wrote in 2014, on the engineering blog',
    'career_change#show' => 'one week of them (content/blog/career-change)',
    'career_change#view' => 'their view-count beacon, same rules as blog#view',
    'marketing#best_times_to_fish' => 'SEO page',

    # Crawlable directory. Every query derives from Spot.publicly_listed and
    # coordinates go through Spot#display_lat/display_long with a nil viewer.
    'public_spots#index' => 'public spot directory',
    'public_spots#map' => 'public spot map',
    'public_spots#map_data' => 'JSON behind the public spot map',
    'public_spots#state' => 'public spots of one state',
    'public_spots#city' => 'public spots of one city',
    'public_spots#show' => 'one public spot',
    'fish#index' => 'species catalog',
    'fish#show' => 'one species',
    'sitemap#index' => 'sitemap for crawlers',

    # Not crawlable: the signed token in the path is the credential, and every
    # rule is checked again on each request (CatchShare).
    'catch_shares#show' => 'one public catch behind a link its angler sent: species, size, date, name, ' \
                           'city and state; no spot details, throttled per IP',
    'catch_shares#photo' => 'the photo of that catch, asked the same rules: only once screened safe, as a JPEG ' \
                            'with no metadata, throttled with the page',

    # Skipper lets guests try a few prompts; AiController's guest, per-user and
    # global caps and Turnstile guard the cost.
    'ai#chat_index' => 'Skipper chat page, guests included',
    'ai#chat_completions' => 'Skipper prompt, guests included (capped)',

    # The iOS shell needs these before anyone signs in.
    'configurations#ios_v1' => 'Hotwire Native path configuration',
    'well_known#aasa' => 'Apple universal-links association file',

    # Devise: becoming or proving you are a member.
    'users/sessions#new' => 'sign-in form',
    'users/sessions#create' => 'sign-in submit (Turnstile, lockout, throttles)',
    'users/sessions#destroy' => 'sign-out: harmless when already signed out',
    'users/registrations#new' => 'sign-up form',
    'users/registrations#create' => 'sign-up submit (age gate, Turnstile, honeypot)',
    'users/registrations#cancel' => 'Devise: forgets a half-finished sign-up',
    'users/passwords#new' => 'forgot-password form',
    'users/passwords#create' => 'sends the reset email (throttled, no account enumeration)',
    'users/passwords#edit' => 'reset form: the emailed token is the credential',
    'users/passwords#update' => 'reset submit: the emailed token is the credential',
    'users/confirmations#new' => 'resend-confirmation form',
    'users/confirmations#create' => 'resends the confirmation email (throttled)',
    'users/confirmations#show' => 'confirms an account: the emailed token is the credential',

    # Operations. None carries user data.
    'revisions#show' => 'which commit is answering: read by the post-deploy gate, no user data',
    'readiness#show' => 'ok/fail word per dependency for the deploy gate and monitor: no data, throttled',
    # Not open in practice: both answer a bare 404 without the smoke token and
    # can only touch reserved `.invalid` smoke sign-up accounts
    # (spec/requests/smoke_signup_spec.rb). Listed because they have no session.
    'smoke_signups#confirm' => 'production smoke suite: the smoke token is the credential',
    'smoke_signups#destroy' => 'production smoke suite: the smoke token is the credential'
  }.freeze

  # Routes mounted by Rails and gems (see RouteCoverage::FRAMEWORK_CONTROLLER_PREFIXES).
  #   :open   anyone may call it, by design
  #   :closed must refuse everyone: nothing in this app uses it
  #   :token  the unguessable signed value in the URL is the credential
  FRAMEWORK = {
    'rails/health#show' => :open, # liveness probe, no data
    'turbo/native/navigation#recede' => :open, # static placeholder pages the iOS shell navigates to
    'turbo/native/navigation#resume' => :open,
    'turbo/native/navigation#refresh' => :open,

    'active_storage/blobs/redirect#show' => :token, # photo and avatar downloads
    'active_storage/blobs/proxy#show' => :token,
    'active_storage/representations/redirect#show' => :token,
    'active_storage/representations/proxy#show' => :token,
    'active_storage/disk#show' => :token,
    'active_storage/disk#update' => :token,

    # Uploads go through ordinary forms (where photos are moderated).
    'active_storage/direct_uploads#create' => :closed,

    # Inbound email is not used: no ingress is configured.
    'action_mailbox/ingresses/postmark/inbound_emails#create' => :closed,
    'action_mailbox/ingresses/relay/inbound_emails#create' => :closed,
    'action_mailbox/ingresses/sendgrid/inbound_emails#create' => :closed,
    'action_mailbox/ingresses/mandrill/inbound_emails#health_check' => :closed,
    'action_mailbox/ingresses/mandrill/inbound_emails#create' => :closed,
    'action_mailbox/ingresses/mailgun/inbound_emails#create' => :closed,
    'rails/conductor/action_mailbox/inbound_emails#index' => :closed,
    'rails/conductor/action_mailbox/inbound_emails#create' => :closed,
    'rails/conductor/action_mailbox/inbound_emails#new' => :closed,
    'rails/conductor/action_mailbox/inbound_emails#show' => :closed,
    'rails/conductor/action_mailbox/inbound_emails/sources#new' => :closed,
    'rails/conductor/action_mailbox/inbound_emails/sources#create' => :closed,
    'rails/conductor/action_mailbox/reroutes#create' => :closed,
    'rails/conductor/action_mailbox/incinerates#create' => :closed
  }.freeze

  # Actions outside the admin/ namespace that only an admin may run.
  # Empty: the Sentry test endpoint moved to Admin::SentryTestsController
  # (S2F-184). Kept so a future exception has a home.
  ADMIN_ONLY_OUTSIDE_NAMESPACE = {}.freeze

  class << self
    def public?(key)
      PUBLIC.key?(key)
    end

    def admin_only?(key)
      key.start_with?('admin/') || ADMIN_ONLY_OUTSIDE_NAMESPACE.key?(key)
    end

    # App routes that need a signed-in member.
    def protected_entries
      RouteCoverage.entries.reject { |entry| RouteCoverage.framework?(entry.key) || public?(entry.key) }
    end

    def admin_entries
      protected_entries.select { |entry| admin_only?(entry.key) }
    end

    def framework_entries(kind)
      RouteCoverage.entries.select { |entry| FRAMEWORK[entry.key] == kind }
    end
  end
end
