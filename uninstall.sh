#!/usr/bin/env bash
set -euo pipefail

DATA_DIR="$HOME/.local/share/fetch-logos"
CACHE_DIR="$HOME/.cache/fetch-logos"
FF_DIR="$HOME/.config/fastfetch"
FF_CFG="$FF_DIR/config.jsonc"
FF_BAK="$FF_DIR/config.jsonc.pre-fetch-logos.bak"
MODE_FILE="$FF_DIR/logo-mode"
FISH_FN="$HOME/.config/fish/functions/fastfetch.fish"
FISH_BAK="$HOME/.config/fish/functions/fastfetch.fish.pre-fetch-logos.bak"

START_MARK="# >>> fetch-logos >>>"
END_MARK="# <<< fetch-logos <<<"

# Restore pre-existing Fish function backup or remove fetch-logos Fish function (never touch symlinks)
if [[ -L "$FISH_FN" ]]; then
  echo "Note: $FISH_FN is a symlink — skipped modifying it."
elif [[ -f "$FISH_BAK" ]]; then
  mv -f "$FISH_BAK" "$FISH_FN"
  echo "Restored previous Fish function ($FISH_FN)."
elif [[ -f "$FISH_FN" ]] && grep -q "fetch-logos" "$FISH_FN" 2>/dev/null; then
  rm -f "$FISH_FN"
fi

# Remove marked block from Bash / Zsh rc files safely:
# - Never touch symlinks
# - Require exactly one complete START..END block before mutating
# - Write back in-place to preserve permissions, inode, owner, ACLs, and hardlinks
remove_shell_hook() {
  local rc="$1"
  if [[ -L "$rc" ]]; then
    if grep -qF "$START_MARK" "$rc" 2>/dev/null; then
      echo "Note: $rc is a symlink — skipped modifying it. Remove the fetch-logos block from its target manually."
    fi
    return 0
  fi
  [[ -f "$rc" ]] || return 0
  grep -qF "$START_MARK" "$rc" || return 0
  if [[ ! -w "$rc" ]]; then
    echo "Note: $rc is read-only — remove the fetch-logos block manually."
    return 0
  fi

  local counts starts ends start_line end_line
  counts="$(awk -v s="$START_MARK" -v e="$END_MARK" '
    $0 == s { sc++; if (!sl) sl = NR }
    $0 == e { ec++; if (!el) el = NR }
    END { printf "%d %d %d %d\n", sc+0, ec+0, sl+0, el+0 }
  ' "$rc")"
  read -r starts ends start_line end_line <<< "$counts"

  if [[ "$starts" -ne 1 || "$ends" -ne 1 || "$start_line" -ge "$end_line" ]]; then
    echo "Warning: malformed or incomplete fetch-logos marker block in $rc — skipped to avoid data loss." >&2
    return 0
  fi

  local tmp
  tmp="$(mktemp "$(dirname "$rc")/.fetch-logos.rc.XXXXXX")"
  trap 'rm -f "$tmp"' RETURN
  awk -v s="$START_MARK" -v e="$END_MARK" '
    $0 == s { skip = 1; next }
    $0 == e { skip = 0; next }
    !skip { print }
  ' "$rc" > "$tmp"
  cat "$tmp" > "$rc"
  rm -f "$tmp"
  trap - RETURN
}

remove_shell_hook "$HOME/.bashrc"
remove_shell_hook "$HOME/.zshrc"

# Restore user's pre-install config or remove fetch-logos config (never touch symlinks)
rm -f "$MODE_FILE"
if [[ -L "$FF_CFG" ]]; then
  echo "Note: $FF_CFG is a symlink — skipped modifying it."
elif [[ "${1:-}" == "--default" ]]; then
  rm -f "$FF_CFG" "$FF_BAK"
elif [[ -f "$FF_BAK" ]]; then
  mv -f "$FF_BAK" "$FF_CFG"
elif [[ -f "$FF_CFG" ]] && grep -q "fetch-logos/bin/pixelmark" "$FF_CFG" 2>/dev/null; then
  rm -f "$FF_CFG"
fi

# Clean up user data and Sixel cache
rm -rf "$DATA_DIR" "$CACHE_DIR"

echo "Uninstalled fetch-logos."
if [[ -L "$FF_CFG" ]]; then
  echo "Left symlinked config untouched ($FF_CFG)."
elif [[ ! -f "$FF_CFG" ]]; then
  if [[ -f /etc/fastfetch/config.jsonc ]]; then
    echo "Restored system default fastfetch (/etc/fastfetch/config.jsonc)."
  else
    echo "Removed fetch-logos config (fastfetch will use its built-in default)."
  fi
else
  echo "Restored previous user config ($FF_CFG)."
fi
echo "Open a new terminal (or reload your shell) to finish."
