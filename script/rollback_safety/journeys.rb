# frozen_string_literal: true

require_relative 'harness'

module RollbackSafety
  # What the visitors do. Every write is followed by a read that has to show
  # it, so a write that quietly did nothing fails as loudly as one that raised.
  module Journeys
    PASSWORD = ENV.fetch('ROLLBACK_SAFETY_PASSWORD', nil)
    ANGLER = 'angler@example.test'
    FRIEND = 'friend@example.test'
    ADMIN = 'admin@example.test'
    LEAVER = 'leaver@example.test'

    # Pages a signed-in angler lands on. Each must answer 200 for an account
    # that has spots, trips, catches, posts and a crew.
    MEMBER_PAGES = %w[
      /feed /feed?type=posts /feed?type=spots /feed?type=catches /discover /spots /spots?tab=public /spots/new
      /trips /trips/new /catches /catches/new /trophies /profiles /me/edit /users/edit /menu
    ].freeze
    # Pages anyone can open. The directory is fragment-cached in the shared cache.
    PUBLIC_PAGES = %w[
      / /users/sign_in /users/sign_up /fishing-spots /fishing-spots/map /fish /fishing-spot-finder /faq
      /best-times-to-fish /sitemap.xml /ai/fishing_guide /terms-and-conditions /privacy-policy /email_enroll
    ].freeze
    ADMIN_PAGES = %w[
      /admin /admin/ai_usage /admin/engagement /admin/funnel /admin/growth /admin/top_users /admin/new_users
      /admin/last_logged_in /admin/messages /admin/email_prospects /admin/reports
    ].freeze

    # Steps shared by both journeys. `browser` is always passed in, because the
    # side-by-side journey moves one visitor between two servers.
    module Actions
      include RollbackSafety

      def sign_in(server, email, remember: false)
        browser = Browser.new(server)
        browser.post('/users/sign_in', { 'user' => { 'email' => email, 'password' => PASSWORD,
                                                     'remember_me' => remember ? '1' : '0' } })
        check("#{label(browser)}: #{email} signs in") { signed_in?(browser) }
        browser
      end

      def signed_in?(browser)
        browser.get('/spots').code == '200'
      end

      def label(browser)
        browser.server.release.name
      end

      def pages_answer(browser, paths, who)
        bad = paths.reject { |path| browser.get(path).code == '200' }
        check("#{label(browser)}: #{paths.size} #{who} pages answer 200") do
          bad.empty? || raise(Failure, "#{label(browser)}: not 200: #{bad.join(', ')}")
        end
      end

      # Names are shown titleized ("Old-code spot" as "Old Code Spot"), so
      # compare letters and digits only.
      def shows?(browser, path, text)
        response = browser.visit(path)
        response.code == '200' && plain(response.body).include?(plain(text))
      end

      def plain(text)
        text.downcase.gsub(/[^a-z0-9]+/, ' ')
      end

      # Highest id linked from a page, e.g. newest('/spots', 'spots').
      def newest(browser, path, resource)
        browser.visit(path).body.scan(%r{/#{resource}/(\d+)}).flatten.map(&:to_i).max ||
          raise(Failure, "#{label(browser)}: no /#{resource}/<id> link on #{path}")
      end

      def profile_id(browser, name)
        newest(browser, "/profiles?q=#{URI.encode_www_form_component(name)}", 'profiles')
      end

      def create_spot(browser, name, visibility: 'private_spot')
        browser.post('/spots', { 'spot' => { 'name' => name, 'text' => 'Made by the rollback safety check',
                                             'lat' => '27.3364', 'long' => '-82.5307',
                                             'visibility' => visibility } }, from: '/spots/new')
        check("#{label(browser)}: creates the spot #{name.inspect}") { shows?(browser, '/spots', name) }
        newest(browser, '/spots', 'spots')
      end

      # The trip form sends each chosen spot as spots_attributes[n][id]. The
      # same spot is sent twice on purpose: a double-submitted row must not
      # turn into a duplicate join row (the new unique index would reject it).
      def create_trip(browser, name, spot_id:, spot_name:)
        browser.post('/trips', { 'trip' => { 'name' => name, 'start_date' => '2026-12-20', 'end_date' => '2026-12-22',
                                             'spots_attributes' => { '0' => { 'id' => spot_id },
                                                                     '1' => { 'id' => spot_id } } } },
                     from: '/trips/new')
        check("#{label(browser)}: creates the trip #{name.inspect}") { shows?(browser, '/trips', name) }
        id = newest(browser, '/trips', 'trips')
        check("#{label(browser)}: the trip page lists the spot added to it") do
          shows?(browser, "/trips/#{id}", spot_name)
        end
        id
      end

      def create_post(browser, body)
        browser.post('/posts', { 'post' => { 'body' => body } }, from: '/feed')
        id = newest(browser, '/feed?type=posts', 'posts')
        check("#{label(browser)}: shares the post #{body.inspect}") { shows?(browser, "/posts/#{id}", body) }
        id
      end

      def comment_on(browser, path, body)
        browser.post("#{path}/comments", { 'comment' => { 'body' => body } }, from: path)
        check("#{label(browser)}: comments on #{path}") { shows?(browser, "#{path}/comments", body) }
      end

      # Twice: the second click must be a no-op, not a unique-index violation.
      def like(browser, type, id)
        path = "/likes?likeable_type=#{type}&likeable_id=#{id}"
        2.times { browser.post(path, {}, from: '/feed') }
        check("#{label(browser)}: likes #{type} #{id} (and a repeat click is harmless)") do
          browser.visit("/#{type.downcase}s/#{id}").code == '200'
        end
      end

      def follow(browser, name)
        id = profile_id(browser, name)
        2.times { browser.post("/profiles/#{id}/follow", {}, from: "/profiles/#{id}") }
        check("#{label(browser)}: follows #{name} (and a repeat click is harmless)") do
          shows?(browser, "/profiles/#{id}/followers", 'Rollback')
        end
        id
      end

      def log_catch(browser, spot_id:, notes:)
        fish_id = browser.visit('/catches/new').body[/data-value="(\d+)" data-label="Rollback Bass"/, 1] ||
                  raise(Failure, "#{label(browser)}: the catch form does not offer the seeded species")
        browser.post('/catches', { 'catch' => { 'fish_id' => fish_id, 'spot_id' => spot_id, 'weight' => '6.25',
                                                'caught_at' => '2026-12-10T08:30', 'notes' => notes,
                                                'public' => '1' } }, from: '/catches/new')
        id = newest(browser, '/catches', 'catches')
        check("#{label(browser)}: logs a catch") { shows?(browser, "/catches/#{id}", notes) }
        check("#{label(browser)}: the trophy room still renders") { browser.get('/trophies').code == '200' }
        id
      end

      def gone?(browser, path)
        %w[302 303 404].include?(browser.get(path).code)
      end
    end

    # The rollback itself: the old release is the only code running, on a
    # database that main's migrations have already changed.
    class OldOnNewSchema
      include Actions

      def initialize(server)
        @server = server
      end

      def run
        pages_answer(Browser.new(@server), PUBLIC_PAGES, 'public')
        angler = sign_in(@server, ANGLER)
        reads(angler)
        delete_legacy_trip(angler)
        writes(angler)
        join_table_edges(angler)
        unsubscribe(angler)
        admin
        account_deletion
        sign_out(angler)
      end

      private

      def reads(angler)
        pages_answer(angler, MEMBER_PAGES, 'member')
        legacy = %w[spots trips catches].map { |resource| "/#{resource}/#{newest(angler, "/#{resource}", resource)}" }
        friend = profile_id(angler, 'Rollback Friend')
        legacy += ["/profiles/#{friend}", "/profiles/#{friend}/followers", "/profiles/#{friend}/following"]
        pages_answer(angler, legacy, 'pre-migration record')
      end

      # The seed stored an invite address for this trip, in a table main's
      # migrations drop (S2F-074): the old code's delete must not need it.
      def delete_legacy_trip(angler)
        trip = newest(angler, '/trips', 'trips')
        check('old-release: the seeded trip is still listed') { shows?(angler, "/trips/#{trip}", 'Legacy trip') }
        angler.delete("/trips/#{trip}", from: "/trips/#{trip}")
        check('old-release: deletes a trip that had a stored invite address') { gone?(angler, "/trips/#{trip}") }
      end

      def writes(angler)
        spot = create_spot(angler, 'Old-code spot')
        create_trip(angler, 'Old-code trip', spot_id: spot, spot_name: 'Old-code spot')
        post = create_post(angler, 'Old-code post after the migration')
        comment_on(angler, "/posts/#{post}", 'Old-code comment on a post')
        follow(angler, 'Rollback Friend')
        like(angler, 'Post', post)
        like(angler, 'Spot', spot)
        log_catch(angler, spot_id: spot, notes: 'Old-code catch after the migration')
        angler.post('/spots/quick', { 'lat' => '25.7617', 'long' => '-80.1918' }, from: '/spots')
        check('old-release: one-tap quick spot is saved') { shows?(angler, '/spots', 'Quick Spot') }
      end

      # The join tables are where the new constraints are: unique pairs, NOT
      # NULL, foreign keys that cascade. Edit and delete through them.
      def join_table_edges(angler)
        spot = create_spot(angler, 'Old-code doomed spot')
        angler.post("/spots/#{spot}", { 'spot' => { 'name' => 'Old-code renamed spot' } },
                    from: "/spots/#{spot}/edit", method: 'patch')
        check('old-release: edits a spot') { shows?(angler, "/spots/#{spot}", 'Old-code renamed spot') }
        trip = create_trip(angler, 'Old-code doomed trip', spot_id: spot, spot_name: 'Old-code renamed spot')
        angler.delete("/spots/#{spot}", from: "/spots/#{spot}")
        check('old-release: deletes a spot that is on a trip') { gone?(angler, "/spots/#{spot}") }
        check('old-release: that trip still opens') { angler.get("/trips/#{trip}").code == '200' }
        angler.delete("/trips/#{trip}", from: "/trips/#{trip}")
        check('old-release: deletes a trip') { gone?(angler, "/trips/#{trip}") }
      end

      # email_prospects.email is now NOT NULL and unique.
      def unsubscribe(browser)
        ['prospect@example.test', 'newcomer@example.test', 'newcomer@example.test', ''].each do |email|
          browser.post('/email', { 'email' => email }, from: '/email_enroll')
        end
        check('old-release: unsubscribe form copes with a known, a new, a repeated and a blank address') { true }
      end

      def admin
        admin = sign_in(@server, ADMIN)
        pages_answer(admin, ADMIN_PAGES, 'admin')
        %w[prospect@example.test admin-added@example.test admin-added@example.test].each do |email|
          admin.post('/admin/email_prospects', { 'email_prospect' => { 'email' => email } },
                     from: '/admin/email_prospects')
        end
        check('old-release: admin adds an email prospect; a duplicate is refused without an error') do
          shows?(admin, '/admin/email_prospects', 'admin-added@example.test')
        end
      end

      # Deleting an account goes through every table that points at users,
      # including the join tables that now carry foreign keys.
      def account_deletion
        leaver = sign_in(@server, LEAVER)
        leaver.delete('/users', from: '/users/edit')
        check('old-release: an account with a spot, a trip and a post deletes itself') { !signed_in?(leaver) }
        again = Browser.new(@server)
        again.post('/users/sign_in', { 'user' => { 'email' => LEAVER, 'password' => PASSWORD } })
        check('old-release: the deleted account can no longer sign in') { !signed_in?(again) }
      end

      def sign_out(browser)
        browser.delete('/users/sign_out', from: '/feed')
        check('old-release: signs out') { !signed_in?(browser) }
      end
    end

    # A deploy or a rollback in progress: both releases serve the same
    # visitors, database and cache. Then each release reads what the other
    # wrote, which is also what happens when the fixed release is deployed
    # again after a rollback.
    class SideBySide
      include Actions

      def initialize(old, new)
        @old = old
        @new = new
      end

      def run
        [[@old, @new], [@new, @old]].each do |from, to|
          # One sign-in per direction: the login throttle counts them.
          visitor = sign_in(from, ANGLER)
          session_carries_over(visitor, from, to)
          form_carries_over(visitor, to)
          flash_carries_over(visitor, to)
          remember_me_carries_over(from, to)
          cache_carries_over(from, to)
        end
        new_reads_what_old_wrote
        old_reads_what_new_writes
      end

      private

      def session_carries_over(signed_in, from, to)
        visitor = signed_in.on(to)
        check("a session started on #{from.release.name} is still signed in on #{to.release.name}") do
          signed_in?(visitor)
        end
        back = visitor.on(from)
        check("...and still is back on #{from.release.name} with the cookie #{to.release.name} re-issued") do
          signed_in?(back)
        end
      end

      def remember_me_carries_over(from, to)
        visitor = sign_in(from, FRIEND, remember: true).on(to)
        visitor.cookies.select! { |name, _| name == 'remember_user_token' }
        check("#{from.release.name} set a remember-me cookie") { visitor.cookies.any? }
        check("a remember-me cookie from #{from.release.name} signs in on #{to.release.name}") do
          signed_in?(visitor)
        end
      end

      # A page rendered by one release, submitted to the other: the CSRF token
      # has to be accepted, and the flash set by the redirect has to be
      # readable by whichever release renders the next page.
      def form_carries_over(visitor, to)
        from = visitor.server
        token = visitor.csrf_token('/feed')
        body = "Form rendered by #{from.release.name}, submitted to #{to.release.name}"
        there = visitor.on(to)
        response = there.post('/posts', { 'post' => { 'body' => body } }, token: token)
        check("#{to.release.name} accepts a form (CSRF token) rendered by #{from.release.name}") do
          response.is_a?(Net::HTTPRedirection) && shows?(there, '/feed?type=posts', body)
        end
      end

      def flash_carries_over(visitor, to)
        from = visitor.server
        body = "Flash set by #{from.release.name}"
        redirect = visitor.post('/posts', { 'post' => { 'body' => body } }, from: '/feed')
        landing = visitor.on(to).follow(redirect)
        check("a flash message set by #{from.release.name} is shown by #{to.release.name}") do
          landing.code == '200' && plain(landing.body).include?('post shared')
        end
      end

      def cache_carries_over(from, to)
        RollbackSafety.flush_cache(ENV.fetch('REDIS_URL'))
        pages_answer(Browser.new(from), PUBLIC_PAGES, 'public (filling the shared cache)')
        pages_answer(Browser.new(to), PUBLIC_PAGES, "public (cache filled by #{from.release.name})")
      end

      def new_reads_what_old_wrote
        angler = sign_in(@new, ANGLER)
        pages_answer(angler, MEMBER_PAGES, 'member')
        check('new-release: lists the spot, trip and catch the old release created') do
          shows?(angler, '/spots', 'Old-code spot') && shows?(angler, '/trips', 'Old-code trip') &&
            shows?(angler, "/catches/#{newest(angler, '/catches', 'catches')}", 'Old-code catch')
        end
        trip = newest(angler, '/trips', 'trips')
        check('new-release: opens a trip the old release created') do
          angler.get("/trips/#{trip}").code == '200'
        end
        angler.delete("/trips/#{trip}", from: "/trips/#{trip}")
        check('new-release: its creator can delete that trip') { gone?(angler, "/trips/#{trip}") }
        pages_answer(sign_in(@new, ADMIN), ADMIN_PAGES, 'admin')
      end

      def old_reads_what_new_writes
        angler = sign_in(@new, ANGLER)
        spot = create_spot(angler, 'New-code spot')
        trip = create_trip(angler, 'New-code trip', spot_id: spot, spot_name: 'New-code spot')
        post = create_post(angler, 'New-code post')
        comment_on(angler, "/posts/#{post}", 'New-code comment')
        like(angler, 'Post', post)
        follow(angler, 'Rollback Admin')
        catch_id = log_catch(angler, spot_id: spot, notes: 'New-code catch')

        rolled_back = angler.on(@old)
        pages_answer(rolled_back, MEMBER_PAGES, 'member')
        written = ["/spots/#{spot}", "/trips/#{trip}", "/posts/#{post}", "/catches/#{catch_id}",
                   "/profiles/#{profile_id(rolled_back, 'Rollback Angler')}"]
        pages_answer(rolled_back, written, 'new-release record')
        check('old-release: shows the comment the new release saved') do
          shows?(rolled_back, "/posts/#{post}/comments", 'New-code comment')
        end
        rolled_back.post("/spots/#{spot}", { 'spot' => { 'name' => 'New-code spot, renamed by old code' } },
                         from: "/spots/#{spot}/edit", method: 'patch')
        check('old-release: edits a spot the new release created') do
          shows?(rolled_back, "/spots/#{spot}", 'renamed by old code')
        end
        rolled_back.delete("/trips/#{trip}", from: "/trips/#{trip}")
        check('old-release: deletes a trip the new release created') { gone?(rolled_back, "/trips/#{trip}") }
      end
    end
  end
end
