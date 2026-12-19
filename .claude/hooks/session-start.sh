#!/usr/bin/env bash
# SessionStart hook (.claude/settings.json). Gets a fresh Claude Code on the web
# container ready for bin/verify: right Node, services up, gems and packages
# installed, test DB prepared. Local sessions (your Mac) are left alone.
#
# Never fails the session: every step logs and carries on, so a missing piece
# shows up as a clear message instead of a broken start.
set -uo pipefail
[[ "${CLAUDE_CODE_REMOTE:-}" == "true" ]] || exit 0
cd "${CLAUDE_PROJECT_DIR:-$(dirname "$0")/../..}" || exit 0

log() { echo "[session-start] $*"; }

# Node: package.json wants >=24; cloud images ship several under /opt.
if [[ -x /opt/node24/bin/node ]] && ! node -v 2>/dev/null | grep -q '^v2[4-6]'; then
  export PATH="/opt/node24/bin:$PATH"
  [[ -n "${CLAUDE_ENV_FILE:-}" ]] && echo 'export PATH="/opt/node24/bin:$PATH"' >> "$CLAUDE_ENV_FILE"
  log "using Node $(node -v)"
fi

# Ruby: Gemfile pins .ruby-version. The image's ruby-build can be older than
# the pinned patch release, so when rbenv doesn't know it, build it with a
# fresh ruby-build from GitHub (needs github.com and cache.ruby-lang.org; about
# 5 minutes once per container). Without the right Ruby nothing boots: no
# specs, no `bin/dev`, no flag-rollout screenshots.
want="$(cat .ruby-version)"
if ! ruby -v 2>/dev/null | grep -q "ruby $want"; then
  if command -v rbenv >/dev/null && rbenv install -s "$want" >/dev/null 2>&1; then
    log "installed Ruby $want"
  elif command -v rbenv >/dev/null && fresh="$(mktemp -d)" &&
       git clone -q --depth 1 https://github.com/rbenv/ruby-build.git "$fresh" >/dev/null 2>&1 &&
       MAKE_OPTS=-j"$(nproc)" "$fresh/bin/ruby-build" "$want" "$(rbenv root)/versions/$want" >/dev/null 2>&1; then
    rbenv rehash >/dev/null 2>&1
    gem install bundler -N -q >/dev/null 2>&1
    log "installed Ruby $want with a fresh ruby-build"
  else
    log "Ruby $want is not available (have $(ruby -e 'print RUBY_VERSION' 2>/dev/null))."
    log "Allow github.com and cache.ruby-lang.org in the environment's network settings so it can be built."
  fi
fi

# Services: Postgres (as a superuser role for the shell user) and Redis.
if command -v pg_isready >/dev/null && ! pg_isready -q 2>/dev/null; then
  (sudo service postgresql start || service postgresql start) >/dev/null 2>&1 && log "started Postgres"
fi
if command -v psql >/dev/null; then
  sudo -u postgres psql -qtc "SELECT 1 FROM pg_roles WHERE rolname = '$(whoami)'" 2>/dev/null | grep -q 1 ||
    sudo -u postgres psql -qc "CREATE ROLE \"$(whoami)\" SUPERUSER LOGIN" >/dev/null 2>&1
fi
if command -v redis-server >/dev/null && ! redis-cli ping >/dev/null 2>&1; then
  redis-server --daemonize yes >/dev/null 2>&1 && log "started Redis"
fi

# Gems. A fresh Ruby can leave the first install half done (a flaky download,
# or a native extension racing the parallel jobs), so try twice, the second
# time one job at a time, and say why if it still fails.
if ! bundle check >/dev/null 2>&1; then
  bundle install --jobs 8 >/dev/null 2>&1 ||
    bundle install --jobs 1 --retry 3 >/tmp/session-start-bundle.log 2>&1 || {
      log "bundle install failed; last lines of /tmp/session-start-bundle.log:"
      tail -5 /tmp/session-start-bundle.log | sed 's/^/[session-start]   /'
    }
fi
yarn install --frozen-lockfile >/dev/null 2>&1 || log "yarn install failed"
(yarn build && yarn build:css) >/dev/null 2>&1 || log "asset build failed (request and system specs need it)"
RAILS_ENV=test bin/rails db:prepare >/tmp/session-start-db.log 2>&1 || {
  log "test DB prepare failed; last lines of /tmp/session-start-db.log:"
  tail -5 /tmp/session-start-db.log | sed 's/^/[session-start]   /'
}

log "ready: bin/spec-for for the inner loop, bin/verify before hand-off"
exit 0
