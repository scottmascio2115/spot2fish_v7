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

# Ruby: Gemfile pins .ruby-version. rbenv can only build it if the container's
# network allows cache.ruby-lang.org.
want="$(cat .ruby-version)"
if ! ruby -v 2>/dev/null | grep -q "ruby $want"; then
  if command -v rbenv >/dev/null && rbenv install -s "$want" >/dev/null 2>&1; then
    log "installed Ruby $want"
  else
    log "Ruby $want is not available (have $(ruby -e 'print RUBY_VERSION' 2>/dev/null))."
    log "Allow cache.ruby-lang.org in the environment's network settings so rbenv can install it."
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

bundle check >/dev/null 2>&1 || bundle install --jobs 8 >/dev/null 2>&1 || log "bundle install failed"
yarn install --frozen-lockfile >/dev/null 2>&1 || log "yarn install failed"
(yarn build && yarn build:css) >/dev/null 2>&1 || log "asset build failed (request and system specs need it)"
RAILS_ENV=test bin/rails db:prepare >/dev/null 2>&1 || log "test DB prepare failed"

log "ready: bin/spec-for for the inner loop, bin/verify before hand-off"
exit 0
