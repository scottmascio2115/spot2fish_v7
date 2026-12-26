# frozen_string_literal: true

require 'json'

module LoadTest
  # Signs anglers in and opens pages at a fixed rate, the way real visitors do:
  # the next one arrives on time whether or not the last one was answered. A
  # page's time is counted from when it should have been asked for, so waiting
  # in line behind slow pages shows up instead of hiding (a client that waits
  # for each answer before asking again would slow down together with the app).
  class Traffic
    # Path => how many of every 100 pages. `n` is the angler's id.
    PAGES = {
      '/feed' => 30, '/discover' => 10, '/spots' => 10, '/catches' => 10, '/spots/%<own_spot>d' => 10,
      '/fishing-spots/load-spot-%<public_spot>d' => 15, '/' => 5, '/profiles' => 5, :log_a_catch => 5
    }.freeze
    GUEST_PAGES = %r{\A/(fishing-spots/.*)?\z}
    CLIENTS = 80

    Result = Struct.new(:page, :code, :ms, keyword_init: true) do
      def ok? = code.between?(200, 399)
    end
    Angler = Struct.new(:id, :ip, :cookie, :csrf, :chat_id, keyword_init: true)

    attr_reader :anglers

    def initialize(server, password:, anglers: 20, random: Random.new(20_261_226))
      @server = server
      @password = password
      @random = random
      @anglers = Array.new(anglers) { |i| sign_in(1 + (i * 200)) }
      @deck = PAGES.flat_map { |page, share| [page] * share }
    end

    # Opens `rate` pages a second for `seconds`; returns every Result.
    def run(rate:, seconds:)
      plan = Array.new((rate * seconds).to_i) { |i| [i / rate.to_f, *request_for(@deck.sample(random: @random))] }
      started = RuntimeSmoke.monotonic
      queue = Queue.new(plan).close
      Array.new(CLIENTS) { Thread.new { work(queue, started) } }.flat_map(&:value)
    end

    # One Skipper question; returns [the HTTP code, the page's text].
    def ask_skipper(angler, question: 'What lure should I throw for bass today?')
      response = post('/ai/fishing_guide', angler, { prompt: question, chat_id: angler.chat_id },
                      'Accept' => 'text/vnd.turbo-stream.html')
      [response.code.to_i, response.body.to_s.dup.force_encoding('UTF-8')]
    rescue SystemCallError, Timeout::Error, EOFError
      [0, '']
    end

    # Opens Skipper once, which gives the angler a chat to ask in.
    def open_skipper(angler)
      page = @server.get('/ai/fishing_guide', headers: headers(angler))
      angler.chat_id = page.body[/name="chat_id"[^>]*value="(\d+)"/, 1] ||
                       page.body[/value="(\d+)"[^>]*name="chat_id"/, 1] ||
                       RuntimeSmoke.fail!("Skipper's page (#{page.code}) has no chat")
    end

    def self.percentile(results, share)
      sorted = results.map(&:ms).sort
      sorted[((share / 100.0) * sorted.size).ceil - 1]
    end

    private

    def work(queue, started)
      results = []
      while (at, page, angler = queue.pop)
        wait = started + at - RuntimeSmoke.monotonic
        sleep(wait) if wait.positive?
        code = visit(page, angler)
        results << Result.new(page: page.to_s, code: code, ms: ((RuntimeSmoke.monotonic - started - at) * 1000).round)
      end
      results
    end

    def visit(page, angler)
      response = if page == :log_a_catch then log_a_catch(angler)
                 else @server.get(address(page, angler), headers: headers(angler, guest: page.match?(GUEST_PAGES)))
                 end
      response.code.to_i
    rescue SystemCallError, Timeout::Error, EOFError
      0
    end

    def request_for(page) = [page, @anglers.sample(random: @random)]

    # Angler n owns spot n - 1; every odd-numbered spot is public.
    def address(page, angler)
      format(page, own_spot: [angler.id - 1, 1].max, public_spot: (@random.rand(1..4_999) * 2) + 1)
    end

    def log_a_catch(angler)
      post('/catches', angler, { 'catch[fish_id]' => 1 + (angler.id % 60), 'catch[weight]' => '3.2',
                                 'catch[caught_at]' => Time.now.utc.iso8601 })
    end

    # Every angler comes from an address of their own, as behind the router, so
    # the per-address rate limits treat them as separate people.
    def headers(angler, guest: false)
      { 'X-Forwarded-For' => angler.ip, 'User-Agent' => 'Spot2FishLoadTest', 'Accept' => 'text/html' }
        .merge(guest ? {} : { 'Cookie' => angler.cookie })
    end

    def post(path, angler, form, extra = {})
      body = URI.encode_www_form(form.merge('authenticity_token' => angler.csrf))
      @server.post(path, body: body, headers: headers(angler).merge(extra))
    end

    def sign_in(id)
      angler = Angler.new(id: id, ip: "203.0.113.#{(id / 200) + 1}")
      page = @server.get('/users/sign_in', headers: headers(angler, guest: true))
      angler.cookie = cookies(page)
      angler.csrf = page.body[/name="authenticity_token" value="([^"]+)"/, 1]
      signed_in = post('/users/sign_in', angler,
                       { 'user[email]' => "angler#{id}@example.test", 'user[password]' => @password })
      angler.cookie = cookies(signed_in)
      home = @server.get('/feed', headers: headers(angler))
      RuntimeSmoke.fail!("angler #{id} could not sign in (#{signed_in.code}, #{home.code})") unless home.code == '200'

      angler.cookie = cookies(home) unless cookies(home).empty?
      angler.csrf = home.body[/name="csrf-token" content="([^"]+)"/, 1]
      angler
    end

    def cookies(response) = response.get_fields('set-cookie').to_a.map { |c| c.split(';').first }.join('; ')
  end
end
