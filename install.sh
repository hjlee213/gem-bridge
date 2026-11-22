#!/usr/bin/env bash
# Install the gem bridge for the current user (Linux, systemd --user).
# Files are symlinked from this repo, so `git pull` updates them in place;
# run this script again after a pull that changes the systemd unit.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LITELLM_SPEC="${LITELLM_SPEC:-litellm[proxy]==1.110.2}"   # version this repo was tested with

BIN_DIR="$HOME/.local/bin"
BRIDGE_DIR="$HOME/.config/gem-bridge"
UNIT_DIR="$HOME/.config/systemd/user"
SKILL_DIR="$HOME/.claude/skills/gem"
CLAUDE_GEM_DIR="$HOME/.claude-gem"

say() { printf '\033[1m==>\033[0m %s\n' "$*"; }
die() { printf 'install: %s\n' "$*" >&2; exit 1; }

command -v uv >/dev/null || die "uv not found (https://docs.astral.sh/uv/getting-started/installation/)"
command -v claude >/dev/null || die "Claude Code CLI 'claude' not found on PATH (https://code.claude.com/docs/en/quickstart)"
command -v python3 >/dev/null || die "python3 not found"
command -v systemctl >/dev/null || die "systemctl not found (this installer needs systemd --user)"

link() {  # link SRC DEST: replace DEST with a symlink to SRC, keeping a backup of a real file
    local src="$1" dest="$2"
    mkdir -p "$(dirname "$dest")"
    if [ -e "$dest" ] && [ ! -L "$dest" ]; then
        if cmp -s "$src" "$dest"; then rm "$dest"; else mv "$dest" "$dest.bak.$(date +%s)"; say "backed up existing $dest"; fi
    fi
    ln -sfn "$src" "$dest"
}

say "installing LiteLLM ($LITELLM_SPEC) with uv"
uv tool install --force "$LITELLM_SPEC" >/dev/null

say "linking files from $REPO"
chmod +x "$REPO/bin/gem"
link "$REPO/bin/gem"                  "$BIN_DIR/gem"
link "$REPO/bridge/litellm.yaml"      "$BRIDGE_DIR/litellm.yaml"
link "$REPO/bridge/gem_hooks.py"      "$BRIDGE_DIR/gem_hooks.py"
link "$REPO/skill/gem/SKILL.md"       "$SKILL_DIR/SKILL.md"
link "$REPO/claude-gem/settings.json" "$CLAUDE_GEM_DIR/settings.json"

if [ ! -f "$BRIDGE_DIR/env" ]; then
    say "creating $BRIDGE_DIR/env with a new proxy key"
    umask 077
    sed "s/^LITELLM_MASTER_KEY=.*/LITELLM_MASTER_KEY=sk-gem-$(python3 -c 'import secrets;print(secrets.token_hex(24))')/" \
        "$REPO/bridge/env.example" > "$BRIDGE_DIR/env"
fi
chmod 600 "$BRIDGE_DIR/env"

say "installing systemd user service"
mkdir -p "$UNIT_DIR"
cp "$REPO/systemd/gem-bridge.service" "$UNIT_DIR/gem-bridge.service"
systemctl --user daemon-reload
systemctl --user enable gem-bridge.service >/dev/null 2>&1
systemctl --user restart gem-bridge.service

case ":$PATH:" in *":$BIN_DIR:"*) ;; *) say "note: add $BIN_DIR to PATH so 'gem' is found";; esac

if grep -q '^GEMINI_API_KEY=PASTE_YOUR_KEY_HERE' "$BRIDGE_DIR/env"; then
    cat <<EOF

Done, one step left: put your Gemini API key in $BRIDGE_DIR/env
(create it at https://aistudio.google.com/apikey in a project with billing), then run:
  systemctl --user restart gem-bridge
EOF
else
    say "done. Proxy: http://127.0.0.1:4011  (logs: journalctl --user -u gem-bridge)"
fi
