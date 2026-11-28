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

# Returns 0 (true) if target or any parent directory under $HOME is a symlink.
has_symlink_component() {
  local target="$1"
  local base="${HOME%/}"
  if [[ -L "$target" ]]; then
    return 0
  fi
  local rel="${target#"$base"/}"
  if [[ "$rel" == "$target" ]]; then
    return 1
  fi
  local cur="$base" part
  local -a parts=()
  local IFS='/'
  read -ra parts <<< "$rel"
  for part in "${parts[@]}"; do
    [[ -z "$part" ]] && continue
    cur="$cur/$part"
    if [[ -L "$cur" ]]; then
      return 0
    fi
  done
  return 1
}

# Restore pre-existing Fish function backup or remove fetch-logos Fish function (never touch symlinks)
if has_symlink_component "$FISH_FN"; then
  echo "Note: $FISH_FN (or a parent directory) is a symlink — skipped modifying it."
elif [[ -f "$FISH_BAK" ]]; then
  mv -f "$FISH_BAK" "$FISH_FN"
  echo "Restored previous Fish function ($FISH_FN)."
elif [[ -f "$FISH_FN" ]] && grep -q "fetch-logos" "$FISH_FN" 2>/dev/null; then
  rm -f "$FISH_FN"
fi

# Remove marked block from Bash / Zsh rc files safely (pure bash, no awk dependency):
# - Never touch symlinks (file or parent directory)
# - Require exactly one complete START..END block before mutating
# - Write back in-place to preserve permissions, inode, owner, ACLs, and hardlinks
remove_shell_hook() {
  local rc="$1"
  if has_symlink_component "$rc"; then
    if [[ -f "$rc" ]] && grep -qF "$START_MARK" "$rc" 2>/dev/null; then
      echo "Note: $rc (or a parent directory) is a symlink — skipped modifying it. Remove the fetch-logos block from its target manually."
    fi
    return 0
  fi
  [[ -f "$rc" ]] || return 0
  grep -qF "$START_MARK" "$rc" || return 0
  if [[ ! -w "$rc" ]]; then
    echo "Note: $rc is read-only — remove the fetch-logos block manually."
    return 0
  fi

  local starts=0 ends=0 start_line=0 end_line=0 lineno=0 line
  while IFS= read -r line || [[ -n "$line" ]]; do
    lineno=$((lineno + 1))
    if [[ "$line" == "$START_MARK" ]]; then
      starts=$((starts + 1))
      [[ "$start_line" -eq 0 ]] && start_line="$lineno"
    elif [[ "$line" == "$END_MARK" ]]; then
      ends=$((ends + 1))
      [[ "$end_line" -eq 0 ]] && end_line="$lineno"
    fi
  done < "$rc"

  if [[ "$starts" -ne 1 || "$ends" -ne 1 || "$start_line" -ge "$end_line" ]]; then
    echo "Warning: malformed or incomplete fetch-logos marker block in $rc — skipped to avoid data loss." >&2
    return 0
  fi

  local tmp skip=0
  tmp="$(mktemp "$(dirname "$rc")/.fetch-logos.rc.XXXXXX")"
  trap 'rm -f "$tmp"' RETURN
  while IFS= read -r line || [[ -n "$line" ]]; do
    if [[ "$line" == "$START_MARK" ]]; then
      skip=1
      continue
    elif [[ "$line" == "$END_MARK" ]]; then
      skip=0
      continue
    fi
    if [[ "$skip" -eq 0 ]]; then
      printf '%s\n' "$line" >> "$tmp"
    fi
  done < "$rc"
  cat "$tmp" > "$rc"
  rm -f "$tmp"
  trap - RETURN
}

remove_shell_hook "$HOME/.bashrc"
remove_shell_hook "$HOME/.zshrc"

# Restore user's pre-install config or remove fetch-logos config (never touch symlinks)
if ! has_symlink_component "$MODE_FILE"; then
  rm -f "$MODE_FILE"
fi
if has_symlink_component "$FF_CFG"; then
  echo "Note: $FF_CFG (or a parent directory) is a symlink — skipped modifying it."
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
if has_symlink_component "$FF_CFG"; then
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
