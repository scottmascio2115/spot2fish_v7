## Post

You don't need a monster laptop to run five or six AI coding agents at once. I run mine from an ordinary laptop, and most of the time it's just a browser tab.

Each agent in my Spot2Fish loop works in its own git worktree, which means its own copy of the Rails app, its own Postgres test database and its own headless browser. The full test suite takes about 11 minutes locally. Several agents finishing at once is a lot of 11-minute runs on one machine.

So I moved two things. Agents run only the quick checks, then push a branch and let GitHub Actions run the rest: 25 checks side by side, about 55 runner-minutes, done in about 18. And the agents themselves run in Claude Code on the web, each session in its own container with its own database.

It wasn't smooth. I ran out of Actions minutes on day two, tried turning my own laptop into a CI runner, and dropped that the same day. Making the repo public got me free runners, after a full secret scan of the git history turned up an old credential I'd forgotten about.

I wrote up the details, with real CI timings, on the Spot2Fish engineering blog: https://www.spot2fish.com/blog/less-local-compute-for-ai-agents

#softwareengineering #githubactions #aiagents
