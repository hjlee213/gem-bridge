#!/usr/bin/env bash
# Remove the gem bridge. Keeps your API key file, session history and gem state unless --purge.
set -euo pipefail

systemctl --user disable --now gem-bridge.service 2>/dev/null || true
rm -f "$HOME/.config/systemd/user/gem-bridge.service"
systemctl --user daemon-reload

for f in "$HOME/.local/bin/gem" "$HOME/.config/gem-bridge/litellm.yaml" \
         "$HOME/.config/gem-bridge/gem_hooks.py" "$HOME/.claude/skills/gem/SKILL.md" \
         "$HOME/.claude-gem/settings.json"; do
    [ -L "$f" ] && rm "$f"
done
rmdir "$HOME/.claude/skills/gem" 2>/dev/null || true

if [ "${1:-}" = "--purge" ]; then
    rm -rf "$HOME/.config/gem-bridge" "$HOME/.claude-gem" "$HOME/.local/state/gem"
    echo "purged config (including the API key file), gem session history and state"
else
    echo "removed. Kept: ~/.config/gem-bridge/env (API key), ~/.claude-gem, ~/.local/state/gem (use --purge to delete)"
fi
echo "LiteLLM is still installed; remove it with: uv tool uninstall litellm"
