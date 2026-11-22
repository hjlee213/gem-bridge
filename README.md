# gem-bridge

Use Gemini 4 models (Neon, Hydrogen) from inside Claude Code, including the **Claude desktop
app's Code tab**, as delegated sessions billed to your Gemini API credits instead of your Claude
usage.

Claude (e.g. Opus) stays the orchestrator. When you say "ask Neon about this" or "give this
contract to Hydrogen", it runs `gem` in the background. That starts a separate headless Claude Code
session whose model is Gemini, with Claude Code's full tool loop (Read, Edit, Bash, ...). Claude
only gets the final report back.

```
Claude Code session (Opus, your subscription)
  └─ Bash: gem run -m hydrogen "Implement plans/PLAN.md"         (background)
       └─ claude -p --model gemini-4-hydrogen-medium            (separate CLI session)
            └─ http://127.0.0.1:4011  LiteLLM proxy (systemd user service)
                 └─ Gemini API  (your key → your Cloud credits)
```

## Why this shape

- **The desktop Code tab can't use a proxy.** It injects `ANTHROPIC_BASE_URL=https://api.anthropic.com`
  into every session and ignores `env.ANTHROPIC_BASE_URL` in `settings.json`
  ([docs](https://code.claude.com/docs/en/desktop), [#97574](https://github.com/anthropics/claude-code/issues/97574)).
  So "route one subagent's model to Gemini through a local proxy" (claude-code-router, submux,
  cameo, ...) works in the terminal CLI but not there. Here, a separate CLI process gets the proxy
  instead.
- **Headless, but not fire-and-forget.** A denied tool call doesn't stop the run; it's reported at the
  end. `gem resume <id>` sends a follow-up with full context. `gem status <id>` shows progress.
- **Cheap on Claude tokens.** Only the final report reaches the orchestrator, and a report can be
  posted (e.g. `gh issue comment --body-file`) without Claude retyping it.
- **No Claude credential is involved.** The Gemini sessions authenticate to the local proxy with
  its own key (`ANTHROPIC_AUTH_TOKEN`), so your Claude OAuth login is never sent. History lives in
  `~/.claude-gem`, separate from your own Claude Code sessions.

## Models and defaults

| `gem run -m` | Role | Default effort | Default mode |
|---|---|---|---|
| `neon` (Gemini 4 Neon) | brainstorming / review partner | `high` | `chat`: Read, Glob, Grep, WebFetch, WebSearch only |
| `hydrogen` (Gemini 4 Hydrogen) | worker | `medium` | `work`: edits + Bash, minus a deny list |

Effort is set by model name (`gemini-4-neon-high`, `gemini-4-hydrogen-medium`, ...), and `-e`
picks another level (`low|medium|high|xhigh`). Work mode runs with `--permission-mode dontAsk`, an
allowlist, and a deny list (`git push`, `git reset --hard`, `git clean`, `rm -rf`, `sudo`,
`gh pr merge`, ...). Add rules per session with `--allow` / `--deny`.

## Install (Linux, systemd)

Needs [uv](https://docs.astral.sh/uv/), the [Claude Code CLI](https://code.claude.com/docs/en/quickstart)
(`claude` on PATH), Python 3.8+, and a Gemini API key with billing. The key comes from
[AI Studio](https://aistudio.google.com/apikey). Google AI Pro/Ultra plans include monthly Cloud
credits usable for the Gemini API
([how to claim](https://aistudio.google.com/learn/use-google-ai-plan-credits-in-ai-studio)).

```bash
git clone <this repo> ~/gem-bridge && cd ~/gem-bridge
./install.sh
$EDITOR ~/.config/gem-bridge/env        # set GEMINI_API_KEY
systemctl --user restart gem-bridge
```

`install.sh` installs LiteLLM with `uv tool` (pinned to the tested version) and symlinks `gem`,
the proxy config, the hook, and the Claude Code skill from the repo, so `git pull` updates them. It
also creates `~/.config/gem-bridge/env` with a random proxy key if missing, and enables
`gem-bridge.service` on 127.0.0.1:4011. `./uninstall.sh` reverses it (`--purge` also deletes the
key file and history).

## Use

You normally don't type these. The bundled skill (`~/.claude/skills/gem`) teaches Claude Code
when and how to run them, so "brainstorm this with Neon" is enough.

```bash
gem run -m neon -n design -f brief.md                 # new session (prompt: arg, -f FILE, or - for stdin)
gem resume design-1a2b "Here's my counterpoint: ..."  # follow-up, same context
gem run -m hydrogen "Implement plans/PLAN_gemini.md; run the tests"
gem resume hyd-3c4d --allow 'Bash(npm install:*)' "allowed now, continue"
gem status            # list sessions with status and estimated cost
gem status hyd-3c4d   # recent tool calls and latest text
gem result hyd-3c4d   # print the final report again
gem stop hyd-3c4d     # interrupt; continue later with resume
```

Each run prints a header (status, steps, time, estimated Gemini cost, policy denials, report path),
then the final report.

## What the proxy layer fixes

Found while testing Claude Code CLI 2.1.323 → LiteLLM 1.110.2 → Gemini 4:

- **Effort drift.** Claude Code sends its own `thinking` / `output_config.effort`. LiteLLM maps
  some of them onto Gemini's `thinkingLevel`, overriding the configured level (e.g. adaptive
  thinking turned Neon high into medium). `bridge/gem_hooks.py` strips these fields so the model
  name decides.
- **Explicit caching.** Claude Code's `cache_control` markers become Gemini explicit context
  caching, which Gemini 4 rejects (`Explicit caching is not supported`). The hook strips them;
  Gemini 4's implicit caching still applies.
- **Neon not in LiteLLM's model map yet.** `bridge/litellm.yaml` registers its capabilities
  (incl. `xhigh`) and prices.
- **Cooldowns.** Disabled. With one deployment per model name, a cooldown after a single error
  would just mean "no deployments available".

## Limits

- No mid-run messages. `gem stop`, then `gem resume` with the new instruction.
- WebSearch works but returns no source URLs. WebFetch page summaries run on Hydrogen low.
- The deny list is a guardrail, not a sandbox: work mode can run arbitrary Bash in the working
  directory. Run it in a repo or worktree you can reset.
- The proxy uses about 400 MB of RAM while idle (CPU about 0).
- Costs are estimates from token counts × list prices. The Cloud Billing console is the source of
  truth, and it updates with a delay of hours.
- Linux + systemd only as packaged. Elsewhere, run the `ExecStart` line of
  `systemd/gem-bridge.service` yourself.

## Layout

```
bin/gem                       CLI wrapper (Python, stdlib only)
bridge/litellm.yaml           proxy config: model names per effort, Neon registration
bridge/gem_hooks.py           pre-call hook: strips effort fields and cache_control
bridge/env.example            template for ~/.config/gem-bridge/env (real keys never go in the repo)
systemd/gem-bridge.service    user service, 127.0.0.1:4011
skill/gem/SKILL.md            Claude Code skill: when/how the orchestrator uses gem
claude-gem/settings.json      settings for the Gemini sessions (no Claude co-author attribution)
```
