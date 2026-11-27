#!/usr/bin/env bash
set -euo pipefail

DATA_DIR="$HOME/.local/share/omarchy-fetch-logos"
CACHE_DIR="$HOME/.cache/omarchy-fetch-logos"
FF_DIR="$HOME/.config/fastfetch"
FF_CFG="$FF_DIR/config.jsonc"
FF_BAK="$FF_DIR/config.jsonc.pre-omarchy-fetch-logos.bak"
MODE_FILE="$FF_DIR/logo-mode"
FISH_FN="$HOME/.config/fish/functions/fastfetch.fish"

START_MARK="# >>> omarchy-fetch-logos >>>"
END_MARK="# <<< omarchy-fetch-logos <<<"

# Remove Fish function if it belongs to omarchy-fetch-logos
if [[ -f "$FISH_FN" ]] && grep -q "omarchy-fetch-logos" "$FISH_FN" 2>/dev/null; then
  rm -f "$FISH_FN"
fi

# Remove marked block from Bash / Zsh rc files
remove_shell_hook() {
  local rc="$1"
  [[ -f "$rc" ]] || return 0
  grep -qF "$START_MARK" "$rc" || return 0
  local tmp
  tmp="$(mktemp)"
  awk -v s="$START_MARK" -v e="$END_MARK" '
    $0 == s { skip = 1; next }
    $0 == e { skip = 0; next }
    !skip { print }
  ' "$rc" > "$tmp"
  mv "$tmp" "$rc"
}

remove_shell_hook "$HOME/.bashrc"
remove_shell_hook "$HOME/.zshrc"

# Restore Omarchy default fastfetch (/etc/fastfetch/config.jsonc) or user's pre-install backup
rm -f "$MODE_FILE"
if [[ "${1:-}" == "--default" ]]; then
  rm -f "$FF_CFG" "$FF_BAK"
elif [[ -f "$FF_BAK" ]]; then
  mv "$FF_BAK" "$FF_CFG"
elif [[ -f "$FF_CFG" ]] && grep -q "omarchy-fetch-logos/bin/pixelmark" "$FF_CFG" 2>/dev/null; then
  rm -f "$FF_CFG"
fi

# Clean up user data and Sixel cache
rm -rf "$DATA_DIR" "$CACHE_DIR"

echo "Uninstalled omarchy-fetch-logos."
if [[ ! -f "$FF_CFG" ]]; then
  echo "Restored Omarchy default fastfetch (/etc/fastfetch/config.jsonc)."
else
  echo "Restored previous user config ($FF_CFG)."
fi
echo "Open a new terminal (or reload your shell) to finish."
