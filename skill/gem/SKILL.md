---
name: gem
description: "Delegate to Gemini 4 models through the local `gem` bridge, which runs them as separate Claude Code CLI sessions billed to the user's Gemini API credits (not Claude usage). Use when the user asks to brainstorm, debate or get a second opinion with Gemini / Neon, or to hand implementation work to Gemini / Hydrogen as a worker; also when a plan says a step goes to Hydrogen or Neon. Covers `gem run/resume/status/result/stop`, the brainstorming protocol for GitHub-issue debates, and the contract → Hydrogen worker flow."
---

# gem: Gemini 4 Neon / Hydrogen as delegated sessions

`gem` (`~/.local/bin/gem`) starts a headless `claude -p` session whose model is Gemini, through a
local LiteLLM proxy (`gem-bridge.service`, 127.0.0.1:4011). It is not a native subagent: the
desktop Code tab cannot route models to a proxy, so the Agent tool and SendMessage don't work for
Gemini. Use `gem` from Bash instead.

| Model | Role | Defaults |
|---|---|---|
| `-m neon` (Gemini 4 Neon) | brainstorming / review partner | effort `high`, mode `chat`: read-only tools (Read, Glob, Grep, WebFetch, WebSearch) |
| `-m hydrogen` (Gemini 4 Hydrogen) | worker | effort `medium`, mode `work`: edits + Bash, with git push / reset --hard / clean, rm -rf, sudo denied |

Override with `-e low|medium|high|xhigh` and `--mode chat|work`. Price per 1M tokens (in / cached / out):
Neon $3 / $0.15 / $15, Hydrogen $1.50 / $0.075 / $7.50. The user's monthly credit is about $10, so
prefer Hydrogen for bulk work and keep prompts tight.

## Commands

```bash
gem run -m neon -n idea -f /path/to/brief.md        # new session; prompt from file, arg, or - (stdin)
gem resume <id> "follow-up message"                  # same session, context kept
gem resume <id> --allow 'Bash(npm install:*)' "..."  # re-run after a policy denial, with an extra allow rule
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
- Output starts with `[gem]` lines (id, status, steps, time, estimated Gemini cost, policy denials,
  report file path), then `--- result ---` and the session's final report. Only that reaches you.
- Gemini sessions can't ask questions mid-run. Put everything they need into the prompt or a brief
  file, and name the files they should read rather than pasting them.
- **Name the exact files to read, and say "read only these".** Left open, Neon explores widely:
  one brainstorming turn read ~25 files (≈500k input tokens, ≈$0.68). A resume after a pause
  re-sends the whole context, and Gemini's implicit cache may have expired by then, so a one-line
  follow-up on a big session can cost ≈$0.45. Start a fresh session for a new topic.
- A denied tool call doesn't stop the session; it shows up under "denied by policy". Decide whether
  to allow it (`--allow`), do it yourself, or tell the user.
- Mid-run instructions are not possible: `gem stop <id>`, then `gem resume <id> "new instruction"`.
- WebSearch works but its results come back without source URLs; ask for WebFetch on a known URL
  when a citation matters. WebFetch page summaries run on Hydrogen low (tens of k tokens per page).

## Brainstorming with Neon (e.g. a GitHub issue debate)

1. Write the brief: the issue body / current state, the format rules, and what you want from Neon
   this round. For an independent round, do not include your own round's text (avoid anchoring).
2. `gem run -m neon -n <topic> -f brief.md` (background). Write your own round meanwhile.
3. Post Neon's reply without retyping it, using the report file from the `[gem] report file:` line:
   `gh issue comment <n> --repo <owner/repo> --body-file <report file>`. Keep the header Neon wrote
   (ask it in the brief to start with a header naming itself, e.g. `## 🧪 Stage N round 1 — Gemini 4 Neon`).
4. Next round: `gem resume <id> -f round2.md` containing the comments it must answer. Chat mode has
   no Bash, so Neon can't run `gh` itself; put the text in the file.
5. Neon's session keeps context across rounds; start a new one per issue or topic.

## Worker flow with Hydrogen

1. Have the plan turned into a contract file (scope, files, acceptance checks, what not to touch),
   e.g. by a Sonnet subagent, saved in the repo (e.g. `plans/PLAN_gemini.md`).
2. `gem run -m hydrogen -n <task> "Implement plans/PLAN_gemini.md. ..."` (background).
3. On completion, verify instead of trusting the report: check `git diff --stat`, run the
   acceptance checks yourself or with a cheap subagent.
4. Corrections go to the same session: `gem resume <id> "the test X fails because ...; fix it"`.

## Troubleshooting

- `proxy not reachable`: `systemctl --user restart gem-bridge`; logs: `journalctl --user -u gem-bridge -n 50`.
- `GEMINI_API_KEY is not set`: the user must put it in `~/.config/gem-bridge/env` (never ask for it in chat).
- Status `error` with 401/403 in output: key invalid or billing/credit problem on the Google side.
- Session history lives in `~/.claude-gem` (separate from the user's Claude Code history);
  gem state, logs and reports in `~/.local/state/gem/<id>/`.
