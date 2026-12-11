# CI on your Mac (self-hosted runner) + pre-push hook

All workflows (`ci.yml`, `ios.yml`, `smoke.yml`) run on `runs-on: [self-hosted, macOS]`,
so they use no GitHub Actions minutes. Until a runner with those labels is online,
jobs sit in **Queued** (up to 24 hours, then they fail).

> **Read "Public repo?" at the bottom before making the repository public.**

## 1. Install the Mac's dependencies

Run these once in Terminal, as the macOS user the runner will run as (your own account is fine).
Skip whatever you already have from local development.

```bash
# Homebrew (https://brew.sh) if missing, then:
brew install postgresql@16 libpq yarn mise
brew services start postgresql@16           # starts now and at every login
brew install --cask google-chrome           # RSpec system specs drive headless Chrome

# Ruby 3.3.14 and Node 24, matching .ruby-version / .node-version.
# (Already using rbenv/asdf/nvm? Keep it; just make sure `ruby -v` and `node -v` match.)
echo 'eval "$(mise activate zsh)"' >> ~/.zshrc && exec zsh
mise use -g ruby@3.3.14 node@24

# Check
ruby -v; node -v; yarn -v; pg_isready -h localhost
```

For the iOS job you also need Xcode 26 (App Store) with the iPhone 17 / iOS 26 simulator:
open Xcode once, accept the license, then `sudo xcode-select -s /Applications/Xcode.app`.

Redis is **not** needed: the test environment uses the in-process cable adapter and a null cache.

## 2. Register the runner

1. On GitHub: **Settings → Actions → Runners → New self-hosted runner**
   (https://github.com/scottmascio2115/spot2fish_v7/settings/actions/runners/new).
2. Pick **macOS** and your architecture (**ARM64** for Apple silicon).
3. Copy the **Download** commands from that page into Terminal. They look like:
   ```bash
   mkdir ~/actions-runner && cd ~/actions-runner
   curl -o actions-runner-osx-arm64-X.Y.Z.tar.gz -L https://github.com/actions/runner/releases/download/vX.Y.Z/actions-runner-osx-arm64-X.Y.Z.tar.gz
   tar xzf ./actions-runner-osx-arm64-X.Y.Z.tar.gz
   ```
   Use the exact version and checksum shown on the page; the token in the next step expires after an hour.
4. **From a terminal where `ruby -v` shows 3.3.14 and `node -v` shows 24**, run the
   **Configure** command from the page:
   ```bash
   ./config.sh --url https://github.com/scottmascio2115/spot2fish_v7 --token <TOKEN FROM THE PAGE>
   ```
   Press Enter to accept the defaults (runner group, name, work folder `_work`).
   The default labels `self-hosted, macOS, ARM64` are what the workflows ask for.

   `config.sh` saves your current `PATH` into `~/actions-runner/.path`. That is how the
   background service finds Ruby, Node, Yarn and Postgres, which is why the terminal matters.
   If you use mise, make sure its shims are in it:
   ```bash
   cat .path   # should contain ~/.local/share/mise/shims (or ~/.rbenv/shims) and /opt/homebrew/bin
   # if not, edit .path to add them, e.g.
   echo "$HOME/.local/share/mise/shims:/opt/homebrew/bin:$(cat .path)" > .path
   ```

## 3. Run it as a service

```bash
cd ~/actions-runner
./svc.sh install     # creates a launchd agent for your user
./svc.sh start
./svc.sh status      # should say "Started"
```

The runner page on GitHub should now show it as **Idle** (green). Logs: `~/Library/Logs/actions.runner.*`.

Notes:
- It is a *user* LaunchAgent: it runs while you are logged in and starts again at login.
- If the Mac sleeps, jobs wait in the queue. To keep it awake while plugged in:
  **System Settings → Battery/Energy → Prevent automatic sleeping when the display is off**,
  or `sudo pmset -c sleep 0`.
- Jobs run one at a time on one runner. A full CI run takes noticeably longer than the
  parallel hosted jobs did.
- Stop / remove: `./svc.sh stop && ./svc.sh uninstall`, then `./config.sh remove --token <token from the Runners page>`.
- After changing `.path` or `.env`: `./svc.sh stop && ./svc.sh start`.

## 4. Check it works

Open (or re-run) a non-draft PR that touches code, and watch **Actions**. If a job fails in
**Mac runner setup**, the error says what is missing (wrong Ruby, Postgres not running, ...).
CI uses its own databases (`spot2fish_ci_test`, `spot2fish_ci_e2e`, `spot2fish_ci_boot`)
and port 3100, so it never touches your dev databases or `bin/dev` on port 3000.

## 5. Pre-push hook

```bash
bin/setup-hooks          # once per clone (bin/setup also runs it)
```

Before each `git push` it runs RuboCop, Brakeman, Vitest and RSpec without system specs.
Pushes that only touch docs, `.claude/`, `work/` or `*.md` are skipped.

| Want | Command |
| --- | --- |
| Skip once | `PRE_PUSH=skip git push` or `git push --no-verify` |
| Run the whole `bin/verify` gate | `PRE_PUSH=full git push` |
| Uninstall | `bin/setup-hooks --uninstall` |

## Public repo? Read this first

GitHub [recommends self-hosted runners only for private repositories](https://docs.github.com/en/actions/hosting-your-own-runners/managing-self-hosted-runners/about-self-hosted-runners#self-hosted-runner-security).
On a public repo, anyone can fork it and open a pull request, and the workflow file in that
PR is the one that runs. A PR that edits `ci.yml` could run any command **on your Mac, as
your user**: read your files, SSH keys, browser data, and anything the Heroku/AWS CLIs are
logged into.

What this repo does about it:
- Every job skips pull requests from forks (`head.repo.full_name == github.repository`).
  This stops honest fork PRs, but a malicious PR can delete that line from its copy of the
  workflow, so it is **not** enough on its own.

If the repo goes public, pick one:
1. **Recommended: go back to GitHub-hosted runners.** Standard hosted runners are free and
   unlimited for public repositories, so the reason for the Mac runner goes away. Revert the
   `runs-on` changes (the PR that added this doc) and remove the runner (step 3).
2. Keep the Mac runner, and set **Settings → Actions → General → "Approval for running fork
   pull request workflows from contributors" → Require approval for all external
   contributors**. Then no fork PR runs until you click Approve, and you must read the
   diff, especially `.github/`, before approving. One careless click is all it takes.

Don't rely on both "public repo" and "Mac runner" without option 2 in place.
