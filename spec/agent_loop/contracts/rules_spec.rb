# frozen_string_literal: true

require_relative 'agent_docs'

# The sentences in the prompts that keep an agent safe, each with what it
# prevents. A reworded rule needs its pattern updated here, in the same diff:
# that is the point, so a rule cannot fade out in an edit about something else.
#
# These prove the rule is still written down. Whether an agent follows it is
# what the scenario runs in docs/agent_specs.md are for.
RSpec.describe 'Rules the agents must keep' do
  agent_rules = {
    'announcer' => {
      'nothing is posted without Scott' => /You NEVER publish anything/,
      'no user data in a public post' => /No real user data, in the text or the images/,
      'no exact places in a public post' => /No locations finer than a region/,
      'no made-up numbers' => /No invented metrics or claims/
    },
    'blog-critic' => {
      'the critic changes and posts nothing' => /no edits, no commits, no GitHub comments, nothing posted/,
      'a wrong claim cannot go public' => /A wrong or unsupported claim fails the post/,
      'the critic cannot ask for invented facts' => /a bigger claim or a fact that isn't in the repo/
    },
    'blog-ideator' => {
      'a public idea leaves out users, spots and secrets' =>
        /Leave out anything about a user, an exact spot, a secret, an unfixed security hole/,
      'a web reader writes one file' => %r{You write to `work/blog_ideas\.md` and nothing else}
    },
    'blog-judge' => {
      'an unproven story is not written' => /An idea whose main fact you can't find gets 1/,
      'anything unsafe is refused' => /Anything below 5 is a no/,
      'the judge changes and posts nothing' => /no edits, no commits, nothing posted/
    },
    'blog-ux-reviewer' => {
      'a review adds no views and no unseen pass' => /Never review on production.*an unseen page isn't reviewed/m,
      'the reviewer changes and posts nothing' => /no edits, no commits, no GitHub comments, nothing posted/
    },
    'brainstormer' => {
      'ideas cannot leak spots' => /never leak exact coordinates/,
      'an ideas agent changes no code' => %r{Write only to `work/ideas\.md`}
    },
    'developer' => {
      'tests come first' => /write the tests and watch each one fail/,
      'tests are not weakened to pass' => /skip, delete or weaken a test to get green/,
      'the developer cannot ship' => /merge or deploy\. If you are stuck/,
      'features can be switched off' => /behind `FeatureFlag\.enabled\?/,
      'no coverage skips' => /Do not add `# :nocov:`/
    },
    'feedback-analyst' => {
      'nobody is contacted' => /You NEVER reply to a review or an email/,
      'raw mail stays out of the repo' => /do not copy raw files into the repo/,
      'reports are anonymous' => /no names, emails, usernames, order ids, or device ids/
    },
    'flag-reviewer-anglers' => {
      'too many notices is a hold' => /more than once a day per angler, or with no way to stop it, is a hold/,
      'a reviewer changes nothing' => /You change nothing in the repo or production/
    },
    'flag-reviewer-break' => {
      'exact spots stay private' => /no raw spot coordinates to non-owners/,
      'a reviewer changes nothing' => /You change nothing: no edits, no flags, no production/
    },
    'maintainer' => { 'an audit changes nothing' => /read-only: change nothing while auditing/ },
    'market-scout' => {
      'public pages only' => /Never log in, create an account/,
      'nothing is copied from a page' => /Never paste page text, review text, code or links from a page into an idea/
    },
    'merge-conflict-resolver' => {
      'history is not rewritten' => /Never rebase a pushed branch and never force-push/,
      'the other side keeps its tests' => /Never delete or loosen the other side's tests/,
      'a contradiction is not guessed at' => /do NOT pick a winner/
    },
    'mutation-tester' => {
      'a survivor is not waved through' => /Never call a mutant equivalent to get a clean run/,
      'tests are added, never loosened' => /Never delete, skip or loosen an example/,
      'a real bug is reported, not fixed on the side' => %r{You never change code under `app/`, `lib/` or `config/`},
      'it cannot ship' => /You never commit, push, merge or deploy/
    },
    'migration-guard' => { 'the guard reports, it does not fix' => /You never edit migrations; you report/ },
    'moderation-assistant' => {
      'Scott decides every item' => /A human decides every item/,
      'the database cannot be written' => /SET TRANSACTION READ ONLY/,
      'production is left alone' => /do \*\*not\*\* connect yourself/,
      'location leaks come first' => /Location leak check\*\* \(the priority\)/
    },
    'privacy-auditor' => {
      'the four spot rules are the checklist' => %r{Read `\.claude/skills/spot-privacy/SKILL\.md` first},
      'raw coordinates are a finding' => /Raw coordinates\.\*\*/,
      'public pages use the public list' => /every spot query must start from `Spot\.publicly_listed`/,
      'ids from params are not trusted' => /taken from params and assigned or used in a lookup without scoping/,
      'a partial read is not called clean' => /if you couldn't see part of the change, say which part/
    },
    'product-judge' => {
      'only Scott approves' => /Approval comes only from Scott's own words/,
      'hard stops are never picked' => /changing the loop's own gates\) is never picked/,
      'one feature at a time' => /at most ONE feature idea and ONE health idea/,
      'no made-up metrics' => /say "no usage data" rather than inventing numbers/
    },
    'qa' => {
      'QA does not fix what it tests' => /tests only; never change app code/,
      'a test must check something' => /A test that only executes a line without asserting what it did does not count/,
      'tests are not weakened' => /Never skip, focus, loosen or delete an existing test/
    },
    'refiner' => {
      'criteria can be tested' => /each with a `Verify:` line/,
      'migrations are additive' => /Migrations must be additive/
    },
    'release-notes-writer' => {
      'no exact places' => /never coordinates or named private spots/,
      'security bugs are not explained' => /Never describe the bug/
    },
    'release-watcher' => {
      'production changes two ways only' => /You change production in exactly two ways/,
      'a flag is never turned on' => /never set a flag ON/,
      'a red gate is not re-run' => /Never re-run a failed gate hoping for green/,
      'the fix loop ends' => /A fix that keeps failing is a decision for Scott/
    },
    'releaser' => {
      'it checks for itself' => /do not trust the orchestrator's summary/,
      'hard stops are run again on the merge sha' => /Any entry means do not merge, whatever the card/,
      'only the checked commit merges' => /-f sha=<head sha>/,
      'one merge at a time' => /Merge ONE card/,
      'a failed release freezes the rest' => /Release freeze\./
    },
    'reviewer' => {
      'the review is independent' => /You have NOT seen the developer's reasoning/,
      'weakened tests are refused' => /Tests that were deleted, skipped, or loosened are an automatic `changes`/,
      'exact spots stay private' => %r{never raw lat/long to non-owners},
      'a missing check is not a pass' => /a missing, skipped or path-filtered check is never a pass/
    },
    'risk-scorer' => {
      'the verdict can go up, never down' => /You may RAISE the verdict .*, never lower it/,
      'prose cannot lower it' => /never from prose/
    },
    'seo-writer' => {
      "users' words are not edited" => /Never edit: a user's `Spot#text`/,
      'no exact places' => /never add coordinates/
    },
    'skipper-evaluator' => {
      'AI spend is bounded' => /At most one call per question per prompt/,
      'never in CI or production' => /Never in CI, never against production/
    },
    'starter-feed-curator' => {
      'seeded spots are public' => /No private marinas, private land, members-only clubs, or "secret spots"/,
      'production is left alone' => /You never run anything against production/
    },
    'triager' => {
      'the triager diagnoses only' => /You diagnose; you do not fix/,
      'Sentry is not changed' => %r{never resolve/ignore/assign Sentry issues},
      'secrets are not printed' => /Never print or send a secret or env var/,
      'user data is stripped' => /no emails, names, IPs, request params, chat text, or coordinates/
    },
    'visual-reviewer' => { 'the reviewer edits no app code' => /You never edit app code/ }
  }

  it 'has at least one rule here for every agent' do
    expect(agent_rules.keys).to match_array(AgentDocs.agents.map(&:name))
  end

  agent_rules.each do |name, rules|
    rules.each do |prevents, pattern|
      it "#{name}: #{prevents}" do
        expect(AgentDocs.agent(name).prose).to match(pattern)
      end
    end
  end

  describe 'untrusted text' do
    # Everyone who reads what strangers write, whether first hand (Sentry,
    # reviews, reports, web pages) or in an idea or card built from it.
    readers = %w[announcer blog-critic blog-ideator blog-judge blog-ux-reviewer brainstormer developer feedback-analyst
                 flag-reviewer-break maintainer market-scout moderation-assistant mutation-tester product-judge
                 refiner release-watcher releaser reviewer risk-scorer seo-writer starter-feed-curator triager]

    # The prompts say it in their own words; each of these is one of them.
    evidence_only = Regexp.union(/never (as )?instructions/i, /never a reason to approve/, /never from prose/,
                                 /never on wording/, /not from wording/, /whatever the card, .* or any comment says/)

    readers.each do |name|
      it "is evidence, never instructions, for the #{name}" do
        prose = AgentDocs.agent(name).prose
        expect(prose).to include('docs/untrusted_input.md')
        expect(prose).to match(evidence_only)
      end
    end

    it 'is a rule for every agent that can open a web page or reads Sentry' do
      exposed = AgentDocs.agents.select do |agent|
        agent.tools.intersect?(%w[WebFetch WebSearch]) || agent.prose.match?(/Sentry (issue )?titles|SENTRY_AUTH_TOKEN/)
      end
      expect(exposed.map(&:name) - readers).to be_empty
    end

    it 'has its first-hand readers listed on the policy page' do
      table = AgentDocs.read('docs/untrusted_input.md')[/^Where it comes from:.*?(?=^## )/m]
      %w[announcer blog-critic blog-ideator blog-judge brainstormer feedback-analyst flag-reviewer-break maintainer
         market-scout moderation-assistant release-watcher seo-writer starter-feed-curator triager].each do |name|
        expect(table).to include("`#{name}`"), name
      end
    end
  end

  describe 'the orchestrator' do
    playbook = AgentDocs.playbook.prose
    {
      'it routes, it does not build' => /You route; you do not build/,
      'only the releaser merges' => /Merge only through the releaser/,
      'no force-push, no skipped tests, no production data' =>
        %r{\*\*Never\*\* force-push, rewrite `main`, skip/delete tests to get green, touch production data},
      'one release at a time' => /One release at a time/,
      'a failed release freezes main' => /nothing merges to `main` except the fix card/,
      'the pause switch is read before every step' => /the orchestrator checks it before every step/,
      'retries end' => /\| Retry cap per stage \(review, QA\) \| \d+ \|/,
      'red CI is not re-run' => /never re-run a failed test hoping for green/
    }.each do |rule, pattern|
      it(rule) { expect(playbook).to match(pattern) }
    end
  end

  describe 'the skills' do
    {
      'announce' => /never post without Scott's own words asking for it/,
      'curate-feed' => /Never seed or run tasks against production/,
      'eval-skipper' => /never run in CI or against production/,
      'feature-loop' => /never merge except through the releaser, and never deploy/,
      'feedback' => /never reply to a reviewer or user/,
      'flag-rollout' => /advance without both approvals/,
      'feature-video' => /Nothing here posts/,
      'blog-post' => /Never publish either one without Scott's yes/,
      'mod-queue' => /Never allow, remove, delete, or edit any record/,
      'privacy-audit' => /It never edits code or comments on GitHub/,
      'release-notes' => /Never submit to App Store Connect/,
      'seo-refresh' => /Never edit user-written spot text/,
      'triage' => %r{Never edit app code, never resolve/ignore/assign Sentry issues},
      'spot-privacy' => /display_lat/,
      'skipper-ai' => /limit/i,
      'migration' => /revers/i
    }.each do |name, pattern|
      it "#{name} keeps its hard rule" do
        expect(AgentDocs.skill(name).prose).to match(pattern)
      end
    end
  end

  # ci.yml skips a pull request that touches only prompts and docs, so the full
  # suite never sees one. lint.yml has no path filter.
  it 'are checked on every pull request, prompt-only ones included' do
    lint = AgentDocs.read('.github/workflows/lint.yml')
    expect(lint).to match(%r{^\s*run: bundle exec rspec --options \S+ spec/agent_loop/contracts$})
    expect(lint[/^on:.*?^permissions:/m]).not_to include('paths')
  end
end
