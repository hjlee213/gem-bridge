---
name: gem
description: "Delegate to Gemini models (Gemini 4 Neon, Gemini Helium, Gemini 4 Hydrogen) through the local `gem` bridge, which runs them as separate headless Antigravity CLI (agy) sessions billed to the user's Google AI subscription or Gemini API credits (not Claude usage). Use when the user asks to brainstorm, debate or get a second opinion with Gemini / Neon, or to hand implementation work to Gemini / Helium (or Hydrogen) as a worker; also when a plan says a step goes to Helium, Hydrogen or Neon. Covers `gem run/resume/status/result/stop`, the brainstorming protocol for GitHub-issue debates, and the contract → Helium worker flow."
---

# gem: Gemini 4 Neon / Gemini Helium as delegated sessions

`gem` (`~/.local/bin/gem`) starts a headless `agy -p` session (Antigravity CLI). It is not a native subagent: the desktop Code tab cannot route models to a
proxy, so the Agent tool and SendMessage don't work for Gemini. Use `gem` from Bash instead.

Billing is `--auth sub` (the user's Google AI plan, via `agy login`) or `--auth api` (their Gemini
API key). The default `auto` picks `api` when a key is set, otherwise `sub`.

- `api`: the session never sees the real key (gem's proxy injects it), runs in a bubblewrap
  namespace, and uses its own agy home.
- `sub`: it uses the user's own agy home. On Termux or with `--no-bwrap` there is **no isolation**,
  so give work mode only a repo or worktree that can be reset. Output ends with the remaining
  quota instead of a cost; when the weekly or 5-hour quota is low, say so before launching more.
  Exit code 3 = quota exhausted. Sessions can't call `ccw` / `gem`; only when the user wants a
  nested delegation, pass `--allow 'command(ccw)'`. The dollar figures below apply to `api` only.

| Model | Role | Defaults |
|---|---|---|
| `-m neon` (Gemini 4 Neon) | brainstorming / review partner | effort `high`, mode `chat`: read files, read-only commands (ls, cat, grep, find, git log/show/diff/status), web search; no writes |
| `-m helium` (Gemini Helium, the default) | worker | effort `medium`, mode `work`: edits + shell, with git push / reset --hard / clean / checkout --, rm -rf, sudo, gh pr merge denied |
| `-m hydrogen` (Gemini 4 Hydrogen) | previous worker | same defaults as Helium; use it only when the user asks for Hydrogen |

Override with `-e low|medium|high|xhigh` and `--mode chat|work`. Price per 1M tokens (in / cached / out):
Neon $3 / $0.15 / $15, Helium and Hydrogen $1.50 / $0.075 / $7.50. Helium succeeds Hydrogen at the
same price (Google says it uses fewer output tokens). The user's monthly credit is about $10, so
prefer Helium for bulk work and keep prompts tight.

## Commands

```bash
gem run -m neon -n idea -f /path/to/brief.md        # new session; prompt from file, arg, or - (stdin)
gem resume <id> "follow-up message"                  # same session, context kept
gem resume <id> --allow 'command(npm install)' "..." # re-run after a policy denial, with an extra allow rule
gem status                                           # list sessions (running/done/stopped, cost so far)
gem status <id>                                      # recent tool calls + latest text of one session
gem result <id>                                      # print the last final report again
gem stop <id>                                        # interrupt; continue later with gem resume
```

Rules:
- **Always launch `gem run` / `gem resume` with the Bash tool's `run_in_background: true`.** Sessions
  take minutes; you are notified when they exit. Don't poll; use `gem status <id>` only when the user
  asks for progress or something looks stuck.
- Run it from the project directory (or pass `-C DIR`); resume uses the session's stored cwd.
- Output starts with `[gem]` lines (id, status, time, estimated Gemini cost per model, policy
  denials, report file path), then `--- result ---` and the session's final report. Only that reaches you.
- Gemini sessions can't ask questions mid-run. Put everything they need into the prompt or a brief
  file, and name the files they should read rather than pasting them.
- **Name the exact files to read, and say "read only these".** Left open, Neon explores widely:
  one brainstorming turn read ~25 files (≈500k input tokens, ≈$0.68). A resume after a pause
  re-sends the whole context, and Gemini's implicit cache may have expired by then, so a one-line
  follow-up on a big session can cost ≈$0.45. Start a fresh session for a new topic.
- Rules for `--allow` / `--deny` use agy syntax: `command(npm install)` (matches commands starting
  with those words), `write_file(path)`. Claude-style `Bash(npm install:*)` is converted.
- A denied tool call shows up under "denied by policy". In chat mode, any command outside the
  read-only list is denied and ends that turn; gem then asks the session once for its final reply
  (the header says so). Decide whether to allow it (`--allow`), do it yourself, or tell the user.
- Mid-run instructions are not possible: `gem stop <id>`, then `gem resume <id> "new instruction"`.
  Stop also kills every command the session started.
- Web search works and returns source links. There is no URL-reading tool with an API key; for a
  specific page, fetch it yourself and put the text in a file, or let a work-mode session `curl` it.
- agy reads `AGENTS.md` / `GEMINI.md`, not `CLAUDE.md`; gem tells the session to read `CLAUDE.md`
  when that is the only one.

## Brainstorming with Neon (e.g. a GitHub issue debate)

1. Write the brief: the issue body / current state, the format rules, and what you want from Neon
   this round. For an independent round, do not include your own round's text (avoid anchoring).
2. `gem run -m neon -n <topic> -f brief.md` (background). Write your own round meanwhile.
3. Post Neon's reply without retyping it, using the report file from the `[gem] report file:` line:
   `gh issue comment <n> --repo <owner/repo> --body-file <report file>`. Keep the header Neon wrote
   (ask it in the brief to start with a header naming itself, e.g. `## 🧪 Stage N round 1 — Gemini 4 Neon`).
4. Next round: `gem resume <id> -f round2.md` containing the comments it must answer. Chat mode
   can't run `gh`, so put the text in the file.
5. Neon's session keeps context across rounds; start a new one per issue or topic.

## Worker flow with Helium

1. Have the plan turned into a contract file (scope, files, acceptance checks, what not to touch),
   e.g. by a Sonnet subagent, saved in the repo (e.g. `plans/PLAN_gemini.md`).
2. `gem run -m helium -n <task> "Implement plans/PLAN_gemini.md. ..."` (background).
3. On completion, verify instead of trusting the report: check `git diff --stat`, run the
   acceptance checks yourself or with a cheap subagent.
4. Corrections go to the same session: `gem resume <id> "the test X fails because ...; fix it"`.

## Troubleshooting

- `'agy' not found` / `'bwrap' not found`: the user must install them (agy 1.5.12+, bubblewrap).
- `agy is not signed in`: the user must run `agy login` in their terminal.
- `GEMINI_API_KEY is not set`: use `--auth sub`, or the user puts the key in `~/.config/gem-bridge/env` (never ask for it in chat).
- Exit code 3, status `credits`, header `Gemini API billing stop`: the prepaid credits are used up
  (or a spend cap / billing setting blocks the key). gem ends the turn at once instead of letting agy
  retry. Don't retry or start new sessions: tell the user to top up at
  https://aistudio.google.com/billing, then `gem resume <id>` continues the same conversation.
- `rate-limited Nx` in the header: plain 429 rate limits that agy retried; not a billing problem.
- Status `error` with an `AGY_ERROR` line mentioning 401/403: key invalid or billing/credit problem
  on the Google side. The proxy's request log is `~/.local/state/gem/<id>/proxy.log`.
- Sessions marked `*` in `gem status` come from the old Claude Code + LiteLLM backend: `gem result`
  works, `gem resume` doesn't.
- gem state, logs and reports live in `~/.local/state/gem/<id>/`; gem's agy history in
  `~/.local/share/gem/agy-home`.
