# frozen_string_literal: true

require 'yaml'
require_relative 'release_watch'

module AgentLoop
  # Moves feature flags through their stages in production, one stage and one
  # change at a time (the flag-rollout skill; docs/feature_flags.yml).
  #
  #   bin/flag status                    every flag: live stage, last change, next step, what blocks it
  #   bin/flag advance <name> --approved-by will-it-break,good-for-anglers [--screenshots DIR]
  #                                      one stage up, then the 30-minute watch; a stage that
  #                                      reaches members needs DIR to hold *phone* and *desktop* shots
  #   bin/flag back <name>               one stage down (a red watch; any agent, any time)
  #   bin/flag cleanup                   flags to retire (on and stable), remove (killed) or decide (stale)
  #   bin/flag announce --drafts DIR     features new to everyone with no DIR/<name>/post.md (or skipped.md)
  #                                      yet: the feature-video skill drafts their video and post
  #
  # The live stage is the FEATURE_<NAME> config var of Heroku's current release
  # (the plain config-vars endpoint can lag; the release's own config is what
  # the dynos run). Changing a config var makes a new release and restarts the
  # dynos: no build, no CI.
  #
  # Nothing here moves a flag that waits for Scott (privacy, ai_spend, an email
  # flag's first real send, the daily email budget); those come back as
  # `needs_scott` with the reason, and he sets the stage himself or records his
  # OK in the registry (scott_approved_first_send).
  class FlagRollout < ReleaseWatch
    REGISTRY = File.expand_path('../../docs/feature_flags.yml', __dir__)
    CARDS = File.expand_path('../../work/cards', __dir__)
    REVIEWERS = %w[will-it-break good-for-anglers].freeze
    SCOTT_ONLY = %w[privacy ai_spend].freeze
    MEMBER_STAGES = /\A(pct:\d+|on)\z/

    EXIT = ReleaseWatch::EXIT.merge(needs_scott: 2)

    def initialize(registry: REGISTRY, cards: CARDS, **)
      super(**)
      @registry_path = registry
      @cards = cards
    end

    def registry = @registry ||= YAML.safe_load_file(@registry_path)

    def flags = registry.fetch('flags')
    def stages = registry.fetch('stages')

    def status
      require!(:heroku)
      config = live_config
      list = release_list
      all = flags.keys.to_h do |name|
        stage = stage_of(config[FeatureFlagKey.key(name)])
        nxt = next_stage(name, stage)
        [name, {
          'class' => flags[name]['class'], 'stage' => stage, 'next' => nxt,
          'changed_at' => last_change(list, name)&.iso8601,
          'needs_scott' => nxt ? scott_reasons(name, nxt, config) : [],
          'waits' => nxt ? wait_reasons(name, stage, list) : [],
          'cleanup' => cleanup_for(name, stage, list)
        }]
      end
      verdict('status', 'flags' => all)
    end

    # Flags that should leave the code: retire (on for everyone and stable),
    # remove (killed), stale (off too long without a decision; Scott's call).
    def cleanup
      due = status['flags'].select { |_, f| f['cleanup'] }
                           .transform_values { |f| f.slice('class', 'stage', 'changed_at', 'cleanup') }
      verdict('cleanup', 'flags' => due)
    end

    # Member features that reached everyone since `announce_from`, are past
    # their watch and have no draft in `drafts` yet, oldest first. Read from
    # what is live, not from this run's memory, so a run that dies before the
    # video is made leaves it to the next one. Drafts only: Scott posts.
    def announce(drafts:)
      raise ArgumentError, "announce needs an existing --drafts folder (got #{drafts.inspect})" unless
        drafts && File.directory?(drafts)

      from = Time.iso8601(registry.fetch('announce_from'))
      watched = @clock.call - (registry.fetch('watch_minutes') * 60)
      due = status['flags'].select do |name, f|
        on_since = f['changed_at'] && Time.iso8601(f['changed_at'])
        f['stage'] == 'on' && !admin_only?(name) && !flags[name]['killed'] &&
          on_since&.between?(from, watched) && Dir.glob(File.join(drafts, name, '{post,skipped}.md')).empty?
      end
      verdict('announce', 'flags' => due.sort_by { |_, f| f['changed_at'] }
                                        .to_h { |name, f| [name, f.slice('class', 'changed_at')] })
    end

    def advance(name, approved_by:, screenshots: nil)
      require!(:heroku)
      entry!(name)
      missing = REVIEWERS - approved_by
      raise ArgumentError, "advance needs both reviewers' approval (missing: #{missing.join(', ')})" if missing.any?

      config = live_config
      list = release_list
      from = stage_of(config[FeatureFlagKey.key(name)])
      to = next_stage(name, from)
      return verdict('blocked', 'flag' => name, 'stage' => from, 'reasons' => ['already on for everyone']) unless to

      scott = scott_reasons(name, to, config)
      return verdict('needs_scott', 'flag' => name, 'stage' => from, 'next' => to, 'reasons' => scott) if scott.any?

      waits = wait_reasons(name, from, list) + screenshot_reasons(name, to, screenshots)
      return verdict('blocked', 'flag' => name, 'stage' => from, 'next' => to, 'reasons' => waits) if waits.any?

      set(name, to).merge('verdict' => 'advanced', 'from' => from, 'watch' => watch_hint(list))
    end

    def back(name)
      require!(:heroku)
      entry!(name)
      from = stage_of(live_config[FeatureFlagKey.key(name)])
      to = previous_stage(name, from)
      return verdict('blocked', 'flag' => name, 'stage' => from, 'reasons' => ['already off']) unless to

      set(name, to).merge('verdict' => 'stepped_back', 'from' => from)
    end

    def self.cli(argv, out: $stdout, rollout: new)
      command = argv.shift
      args, approved, shots, drafts = parse_flag_args(argv)
      result = case command
               when 'status' then rollout.status
               when 'advance' then rollout.advance(args.fetch(0), approved_by: approved, screenshots: shots)
               when 'back' then rollout.back(args.fetch(0))
               when 'cleanup' then rollout.cleanup
               when 'announce' then rollout.announce(drafts: drafts)
               else raise ArgumentError, "unknown command #{command.inspect}"
               end
      out.puts JSON.pretty_generate(result)
      EXIT.fetch({ 'blocked' => :bad, 'needs_scott' => :needs_scott }.fetch(result['verdict'], :ok))
    rescue Blind => e
      out.puts JSON.pretty_generate('verdict' => 'blind', 'missing' => e.message.split(', '))
      EXIT[:blind]
    rescue ArgumentError, IndexError => e
      warn "bin/flag: #{e.message}"
      warn 'usage: bin/flag status | cleanup | announce --drafts DIR | back <name> | ' \
           'advance <name> --approved-by will-it-break,good-for-anglers [--screenshots DIR]'
      EXIT[:usage]
    rescue Error => e
      out.puts JSON.pretty_generate('verdict' => 'error', 'error' => e.message)
      EXIT[:bad]
    end

    def self.parse_flag_args(argv)
      args = []
      approved = []
      shots = drafts = nil
      until argv.empty?
        arg = argv.shift
        case arg
        when '--approved-by' then approved = argv.shift.to_s.split(',').map(&:strip)
        when '--screenshots' then shots = argv.shift.to_s
        when '--drafts' then drafts = argv.shift.to_s
        when /\A--/ then raise ArgumentError, "unknown option #{arg}"
        else args << arg
        end
      end
      [args, approved, shots, drafts]
    end

    # The env key, without loading the app (lib/feature_flag.rb uses Zlib and
    # may read Rails); kept in step by spec/agent_loop/flag_rollout_spec.rb.
    module FeatureFlagKey
      def self.key(name) = "FEATURE_#{name.to_s.upcase.gsub(/[^A-Z0-9]+/, '_')}"
    end

    private

    def entry!(name)
      flags.fetch(name.to_s) { raise ArgumentError, "#{name} is not in docs/feature_flags.yml" }
    end

    def stage_of(value)
      value = value.to_s.strip.downcase
      return 'off' if value.empty? || value == 'off'
      return 'on' if %w[on true 1 all].include?(value)

      value
    end

    def next_stage(name, stage)
      return 'on' if admin_only?(name) && stage != 'on'

      i = stages.index(stage) || stages.index('admins') # an unknown pct goes on to the next listed stage
      stages[i + 1]
    end

    def previous_stage(name, stage)
      return nil if stage == 'off'
      return 'off' if admin_only?(name) || stage == 'admins'

      i = stages.index(stage) || stages.index('on')
      stages[i - 1]
    end

    def admin_only?(name) = flags[name.to_s]['class'] == 'admin_only'

    def scott_reasons(name, to, config)
      entry = flags[name.to_s]
      reasons = []
      reasons << "#{entry['class']} flags are Scott's to move" if SCOTT_ONLY.include?(entry['class'])
      return reasons unless entry['class'] == 'email' && to.match?(MEMBER_STAGES)

      unless entry['scott_approved_first_send']
        reasons << 'first real send to members needs Scott (scott_approved_first_send is empty)'
      end
      budget = registry.fetch('email_budget_per_day')
      total = emails_per_day(config, name)
      reasons << "#{total} emails a day would pass the #{budget}/day budget" if total > budget
      reasons
    end

    # Email that flags reaching members could send in a day, counting `name`
    # as if it already reached them.
    def emails_per_day(config, name)
      flags.sum do |other, entry|
        next 0 unless entry['class'] == 'email'

        reaching = other == name.to_s || stage_of(config[FeatureFlagKey.key(other)]).match?(MEMBER_STAGES)
        reaching ? entry.fetch('emails_per_day').to_i : 0
      end
    end

    def wait_reasons(name, stage, list)
      reasons = []
      now = @clock.call
      soak = registry.fetch('soak_hours')[stage]
      changed = last_change(list, name)
      if soak && changed && now - changed < soak * 3600
        reasons << "soaking at #{stage} until #{(changed + (soak * 3600)).iso8601}"
      end
      busy = list.find { |r| now - Time.iso8601(r['created_at']) < registry.fetch('watch_minutes') * 60 }
      reasons << "release v#{busy['version']} (#{busy['description']}) is still in its watch" if busy
      reasons << 'release freeze: a card is rolled_back' if freeze?
      reasons
    end

    def cleanup_for(name, stage, list)
      return { 'action' => 'remove', 'why' => "killed #{flags[name]['killed']}" } if flags[name]['killed']

      days = days_at_stage(name, list)
      if stage == 'on' && days >= registry.fetch('retire_after_days')
        { 'action' => 'retire', 'why' => "on for everyone for #{days.floor} days" }
      elsif stage == 'off' && days >= registry.fetch('stale_off_days')
        { 'action' => 'stale', 'why' => "off for #{days.floor} days with no kill decision" }
      end
    end

    # Days since the flag last changed. Not in the release history we read
    # means it changed before it: count from the flag's `added` date.
    def days_at_stage(name, list)
      since = last_change(list, name) || Time.parse("#{flags[name].fetch('added')}T00:00:00Z")
      (@clock.call - since) / 86_400.0
    end

    # A step that reaches members needs the "is it good for anglers?" review to
    # have used the feature: a phone and a desktop screenshot in the folder it
    # names. A review from the code alone can take a flag to admins, no further.
    def screenshot_reasons(name, to, dir)
      return [] if admin_only?(name) || !to.match?(MEMBER_STAGES)

      shots = dir ? Dir.glob(File.join(dir, '*.{png,jpg,jpeg}')).map { |f| File.basename(f).downcase } : []
      missing = { 'phone' => /phone|mobile/, 'desktop' => /desktop/ }.reject { |_, re| shots.any? { |f| f.match?(re) } }
      return [] if missing.empty?

      ["#{to} reaches members: needs the anglers review's #{missing.keys.join(' and ')} screenshots " \
       '(--screenshots DIR)']
    end

    def freeze?
      Dir.glob(File.join(@cards, '*.md')).any? { |f| File.read(f).match?(/^status:\s*rolled_back\b/) }
    end

    def last_change(list, name)
      key = FeatureFlagKey.key(name)
      hit = list.find { |r| r['description'].to_s.match?(/\b#{key}\b/) }
      hit && Time.iso8601(hit['created_at'])
    end

    def set(name, stage)
      key = FeatureFlagKey.key(name)
      heroku(:patch, "/apps/#{app}/config-vars", body: { key => stage == 'off' ? nil : stage })
      verdict('set', 'flag' => name.to_s, 'to' => stage, 'since' => @clock.call.iso8601)
    end

    def watch_hint(list)
      live = list.find { |r| r['current'] } || list.first
      commit = live && describe(live)['commit']
      "bin/release-watch watch #{commit} --since #{@clock.call.iso8601} --minutes #{registry.fetch('watch_minutes')}"
    end

    # Deeper than ReleaseWatch#releases: a flag's last change can be weeks back.
    def release_list
      @release_list ||= heroku(:get, "/apps/#{app}/releases", headers: { 'Range' => 'version ..; order=desc, max=200' })
    end

    def live_config
      live = release_list.find { |r| r['current'] } || release_list.first
      raise Error, 'Heroku returned no releases' unless live

      heroku(:get, "/apps/#{app}/releases/#{live['version']}/config-vars")
    end
  end
end
