#!/usr/bin/env bash
# Remove the gem bridge. Keeps your API key file, gem's agy history and gem state unless --purge.
set -euo pipefail

for f in "$HOME/.local/bin/gem" "$HOME/.claude/skills/gem/SKILL.md"; do
    [ -L "$f" ] && rm "$f"
done
rmdir "$HOME/.claude/skills/gem" 2>/dev/null || true

if [ "${1:-}" = "--purge" ]; then
    rm -rf "$HOME/.config/gem-bridge" "$HOME/.local/share/gem" "$HOME/.local/state/gem"
    echo "purged config (including the API key file), gem's agy history and gem state"
else
    echo "removed. Kept: ~/.config/gem-bridge/env (API key), ~/.local/share/gem (agy history), ~/.local/state/gem (use --purge to delete)"
fi
