#!/usr/bin/env bash
# Install the gem bridge for the current user (Linux).
# Files are symlinked from this repo, so `git pull` updates them in place.
# Also removes the old Claude Code + LiteLLM backend (systemd service, proxy config) if present.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN_DIR="$HOME/.local/bin"
BRIDGE_DIR="$HOME/.config/gem-bridge"
SKILL_DIR="$HOME/.claude/skills/gem"

say() { printf '\033[1m==>\033[0m %s\n' "$*"; }
die() { printf 'install: %s\n' "$*" >&2; exit 1; }

command -v agy >/dev/null || die "Antigravity CLI 'agy' not found on PATH (1.5.12 or later)"
command -v python3 >/dev/null || die "python3 not found"
if ! bwrap --dev-bind / / --unshare-pid --proc /proc -- true 2>/dev/null; then
    if [ -n "${TERMUX_VERSION:-}" ] || [ -d /data/data/com.termux/files/usr ]; then
        say "note: no bwrap on Termux: subscription auth only, without isolation"
    else
        say "note: bwrap missing or blocked: API-key auth won't run; subscription needs --no-bwrap"
    fi
fi

link() {  # link SRC DEST: replace DEST with a symlink to SRC, keeping a backup of a real file
    local src="$1" dest="$2"
    mkdir -p "$(dirname "$dest")"
    if [ -e "$dest" ] && [ ! -L "$dest" ]; then
        if cmp -s "$src" "$dest"; then rm "$dest"; else mv "$dest" "$dest.bak.$(date +%s)"; say "backed up existing $dest"; fi
    fi
    ln -sfn "$src" "$dest"
}

# --- old backend (Claude Code CLI -> LiteLLM proxy): remove its service and links
if [ -f "$HOME/.config/systemd/user/gem-bridge.service" ]; then
    say "removing the old LiteLLM proxy service (gem-bridge.service)"
    systemctl --user disable --now gem-bridge.service 2>/dev/null || true
    rm -f "$HOME/.config/systemd/user/gem-bridge.service"
    systemctl --user daemon-reload 2>/dev/null || true
fi
for f in "$BRIDGE_DIR/litellm.yaml" "$BRIDGE_DIR/gem_hooks.py" "$HOME/.claude-gem/settings.json"; do
    [ -L "$f" ] && rm "$f"
done
if [ -f "$BRIDGE_DIR/env" ] && grep -q '^LITELLM_MASTER_KEY=' "$BRIDGE_DIR/env"; then
    sed -i '/^LITELLM_MASTER_KEY=/d' "$BRIDGE_DIR/env"
fi

say "linking files from $REPO"
chmod +x "$REPO/bin/gem"
link "$REPO/bin/gem"            "$BIN_DIR/gem"
link "$REPO/skill/gem/SKILL.md" "$SKILL_DIR/SKILL.md"

if [ ! -f "$BRIDGE_DIR/env" ]; then
    say "creating $BRIDGE_DIR/env"
    mkdir -p "$BRIDGE_DIR"
    (umask 077; cp "$REPO/bridge/env.example" "$BRIDGE_DIR/env")
fi
chmod 700 "$BRIDGE_DIR"
chmod 600 "$BRIDGE_DIR/env"
mkdir -p "$HOME/.local/share/gem/agy-home/.gemini"

case ":$PATH:" in *":$BIN_DIR:"*) ;; *) say "note: add $BIN_DIR to PATH so 'gem' is found";; esac

if grep -q '^GEMINI_API_KEY=PASTE_YOUR_KEY_HERE' "$BRIDGE_DIR/env"; then
    cat <<EOF

Done. No API key set, so gem uses your Google AI subscription: sign in with 'agy login'.
To bill an API key instead, put it in $BRIDGE_DIR/env
(create it at https://aistudio.google.com/apikey in a project with billing).
EOF
    agy login --status >/dev/null 2>&1 || echo "agy is not signed in yet."
else
    say "done. Try: gem run -m hydrogen -e low --mode chat \"say hi\""
fi
if command -v litellm >/dev/null 2>&1 || [ -d "$HOME/.claude-gem" ]; then
    echo "Leftovers from the old backend you can remove yourself:"
    command -v litellm >/dev/null 2>&1 && echo "  uv tool uninstall litellm"
    [ -d "$HOME/.claude-gem" ] && echo "  rm -rf ~/.claude-gem   # old Gemini session history (Claude Code format)"
fi
exit 0
