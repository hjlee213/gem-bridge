# gem-bridge

Use Gemini 4 models (Neon, Hydrogen) from inside Claude Code, including the **Claude desktop
app's Code tab**, as delegated sessions billed to your Gemini API credits instead of your Claude
usage.

Claude (e.g. Opus) stays the orchestrator. When you say "ask Neon about this" or "give this
contract to Hydrogen", it runs `gem` in the background. That starts a headless
[Antigravity CLI](https://antigravity.google) (`agy`) session on your Gemini API key, with agy's
own agent loop (file tools, shell, web search, subagents). Claude only gets the final report back.

```
Claude Code session (Opus, your subscription)
  └─ Bash: gem run -m hydrogen "Implement plans/PLAN.md"            (background)
       ├─ key proxy on 127.0.0.1:<random port>   (a thread in the gem process, holds the real key)
       └─ bwrap namespace: ~/.config/gem-bridge hidden, own PID namespace, ~/.gemini → gem's agy home
            └─ agy -p --model gemini-4-hydrogen-medium      (GEMINI_API_KEY = per-run token)
                 └─ http://127.0.0.1:<port> → Gemini API  (your key → your Cloud credits)
```

## Why this shape

- **The desktop Code tab can't route a subagent's model to a proxy.** It injects
  `ANTHROPIC_BASE_URL=https://api.anthropic.com` into every session and ignores
  `env.ANTHROPIC_BASE_URL` in `settings.json`
  ([docs](https://code.claude.com/docs/en/desktop), [#97574](https://github.com/anthropics/claude-code/issues/97574)).
  So Gemini runs as a separate process that Claude starts from Bash.
- **A native Gemini harness.** agy talks to the Gemini API directly (`modelProvider: "gemini"`),
  so there's no Anthropic-to-Gemini translation layer and nothing to patch (effort fields,
  explicit caching), and no proxy service running all the time.
- **Headless, but not fire-and-forget.** A denied tool call doesn't hang the run. `gem resume <id>`
  sends a follow-up with full context. `gem status <id>` shows progress. `gem stop <id>` interrupts.
- **Cheap on Claude tokens.** Only the final report reaches the orchestrator, and a report can be
  posted (e.g. `gh issue comment --body-file`) without Claude retyping it.

## Key isolation

The agent can run shell commands, so the API key is kept out of its reach:

- The real key is read only by `gem` and used only by its proxy thread, which forwards requests
  carrying the per-run token to `generativelanguage.googleapis.com` with the real key swapped in.
  agy gets `GEMINI_API_KEY=<token>` and `GOOGLE_GEMINI_BASE_URL=http://127.0.0.1:<port>`.
- agy runs under bubblewrap: `~/.config/gem-bridge` (the key file) is an empty tmpfs, and the
  session has its own PID namespace, so it can't see gem's process. When the session ends, the
  namespace is torn down with every command the agent started.
- `~/.gemini` is replaced by `~/.local/share/gem/agy-home/.gemini`: gem's agy history, projects
  and permission rules are separate from your own agy (its OAuth token isn't visible either).

What it doesn't stop: the agent can still call the local proxy with the token while the run
lasts (spending credits, not leaking the key), and work mode can read anything else your user
can read (SSH keys, `gh` tokens, ...). Run work mode in a repo or worktree you can reset.

## Models and modes

| `gem run -m` | Role | Default effort | Default mode |
|---|---|---|---|
| `neon` (Gemini 4 Neon) | brainstorming / review partner | `high` | `chat` |
| `hydrogen` (Gemini 4 Hydrogen) | worker | `medium` | `work` |

`-e` picks another effort (`low|medium|high|xhigh`).

- **chat**: reads files and runs read-only commands (`ls`, `cat`, `grep`, `find`,
  `git log/show/diff/status`, ...), plus web search. File writes are denied, and so is any other
  command, including redirections like `cat a > b`.
- **work**: everything proceeds except a deny list (`git push`, `git reset --hard`, `git clean`,
  `git checkout --`, `rm -rf`, `sudo`, `gh pr merge`, `gh repo delete`).

Add rules per session with `--allow` / `--deny` in agy syntax (`command(npm install)`,
`write_file(path)`). Claude-style `Bash(npm install:*)` is converted.

A headless agy run that hits a command it would have to ask about auto-denies it and ends the
turn without a reply. gem then sends one follow-up asking for the final reply, and lists the
denials in its header.

agy reads `AGENTS.md` / `GEMINI.md`, not `CLAUDE.md`. When a project has only `CLAUDE.md`, gem
tells the session to read it first.

## Install (Linux)

Needs the Antigravity CLI `agy` (1.5.12 or later, for Neon on an API key), bubblewrap (`bwrap`)
with unprivileged user namespaces, Python 3.8+, and a Gemini API key with billing. The key comes
from [AI Studio](https://aistudio.google.com/apikey). Google AI Pro/Ultra plans include monthly
Cloud credits usable for the Gemini API
([how to claim](https://aistudio.google.com/learn/use-google-ai-plan-credits-in-ai-studio)).

```bash
git clone <this repo> ~/gem-bridge && cd ~/gem-bridge
./install.sh
$EDITOR ~/.config/gem-bridge/env        # set GEMINI_API_KEY
```

`install.sh` symlinks `gem` and the Claude Code skill from the repo, so `git pull` updates them,
and creates `~/.config/gem-bridge/env` (mode 600) if missing. It also removes the old LiteLLM
backend's systemd service and links if it finds them. `./uninstall.sh` reverses it (`--purge`
also deletes the key file, gem's agy history and gem state).

Your own agy setup is not touched: each run passes its settings with `--settings` (never saved),
and gem's agy home is separate.

## Use

You normally don't type these. The bundled skill (`~/.claude/skills/gem`) teaches Claude Code
when and how to run them, so "brainstorm this with Neon" is enough.

```bash
gem run -m neon -n design -f brief.md                 # new session (prompt: arg, -f FILE, or - for stdin)
gem resume design-1a2b "Here's my counterpoint: ..."  # follow-up, same context
gem run -m hydrogen "Implement plans/PLAN_gemini.md; run the tests"
gem resume hyd-3c4d --allow 'command(npm install)' "allowed now, continue"
gem status            # list sessions with status and estimated cost
gem status hyd-3c4d   # recent tool calls and latest text
gem result hyd-3c4d   # print the final report again
gem stop hyd-3c4d     # interrupt; continue later with resume
```

Each run prints a header (status, time, estimated Gemini cost per model, policy denials, report
path), then the final report.

## Costs

The proxy reads `usageMetadata` from every Gemini response of the run, so the estimate covers
subagents and web-search grounding calls too. Models without a price in `bin/gem` (the
grounding model) are listed with their tokens but left out of the total. Costs are estimates
(tokens × list prices). The Cloud Billing console is the source of truth, and it updates with a
delay of hours.

## Limits

- No mid-run messages. `gem stop`, then `gem resume` with the new instruction.
- With an API key, agy offers no URL-reading tool. Web search works and returns source links;
  for a specific page, work mode can `curl` it.
- Conversation titles can't be set from the CLI. Each session's first prompt starts with
  `[gem] <id>`, which shows up as its preview in agy's `/resume` list (of gem's agy home).
- agy's own terminal sandbox (`--sandbox`) isn't used: in headless runs it mounts the workspace
  read-only, which breaks work mode.
- Linux only (bubblewrap).

## Layout

```
bin/gem               CLI (Python, stdlib only): sessions, key proxy, bwrap launch, cost
bridge/env.example    template for ~/.config/gem-bridge/env (real keys never go in the repo)
skill/gem/SKILL.md    Claude Code skill: when/how the orchestrator uses gem
```
