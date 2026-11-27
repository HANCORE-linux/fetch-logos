#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DATA_DIR="$HOME/.local/share/omarchy-fetch-logos"
CACHE_DIR="$HOME/.cache/omarchy-fetch-logos"
FF_DIR="$HOME/.config/fastfetch"
FF_CFG="$FF_DIR/config.jsonc"
FF_BAK="$FF_DIR/config.jsonc.pre-omarchy-fetch-logos.bak"
FISH_FN="$HOME/.config/fish/functions/fastfetch.fish"

START_MARK="# >>> omarchy-fetch-logos >>>"
END_MARK="# <<< omarchy-fetch-logos <<<"

# Copy assets, binary, and shell wrappers into user-space (~/.local/share)
mkdir -p "$DATA_DIR/assets/marks" "$DATA_DIR/bin" "$DATA_DIR/shell" "$FF_DIR"
cp -f "$REPO_DIR/assets/"*.png "$DATA_DIR/assets/"
cp -f "$REPO_DIR/assets/marks/"*.png "$DATA_DIR/assets/marks/"
cp -f "$REPO_DIR/bin/pixelmark" "$DATA_DIR/bin/pixelmark"
chmod +x "$DATA_DIR/bin/pixelmark"
cp -f "$REPO_DIR/shell/fastfetch.sh" "$DATA_DIR/shell/fastfetch.sh"
cp -f "$REPO_DIR/shell/fastfetch.fish" "$DATA_DIR/shell/fastfetch.fish"

# Remember repo path for update.sh
printf '%s\n' "$REPO_DIR" > "$DATA_DIR/repo-path"

# Detect distro (or allow explicit override: ./install.sh arch|cachyos|nixos|ubuntu|omarchy)
detect_distro() {
  if [[ -n "${1:-}" && -f "$REPO_DIR/config/${1}.jsonc" ]]; then
    echo "$1"
    return
  fi
  if command -v omarchy-version >/dev/null 2>&1; then
    echo "omarchy"
    return
  fi
  if [[ -r /etc/os-release ]]; then
    local id
    id=$(. /etc/os-release && printf '%s' "${ID:-}" | tr '[:upper:]' '[:lower:]')
    case "$id" in
      cachyos|nixos|ubuntu|arch) echo "$id"; return ;;
    esac
  fi
  echo "arch"
}

DISTRO="$(detect_distro "${1:-}")"
SRC_CFG="$REPO_DIR/config/${DISTRO}.jsonc"

# Back up any pre-existing user fastfetch config once (never touches /etc/fastfetch)
if [[ -L "$FF_CFG" && ! -w "$FF_CFG" ]]; then
  echo "Note: $FF_CFG is a read-only symlink (e.g. NixOS Home Manager) — skipped overwriting it."
else
  if [[ -f "$FF_CFG" && ! -f "$FF_BAK" ]] && ! grep -q "omarchy-fetch-logos/bin/pixelmark" "$FF_CFG" 2>/dev/null; then
    cp "$FF_CFG" "$FF_BAK"
  fi
  cp -f "$SRC_CFG" "$FF_CFG"
fi

# Install Fish function if Fish is installed or configured
if command -v fish >/dev/null 2>&1 || [[ -d "$HOME/.config/fish" ]]; then
  if [[ -L "$FISH_FN" && ! -w "$FISH_FN" ]]; then
    echo "Note: $FISH_FN is a read-only symlink (NixOS Home Manager) — source $DATA_DIR/shell/fastfetch.fish in your config."
  else
    mkdir -p "$(dirname "$FISH_FN")"
    cp -f "$REPO_DIR/shell/fastfetch.fish" "$FISH_FN"
  fi
fi

# Hook Bash / Zsh cleanly via marked block (idempotent, safe across Omarchy & NixOS updates)
add_shell_hook() {
  local rc="$1"
  [[ -f "$rc" ]] || return 0
  if [[ ! -w "$rc" ]]; then
    echo "Note: $rc is read-only (e.g. NixOS Home Manager) — add: source \"$DATA_DIR/shell/fastfetch.sh\""
    return 0
  fi
  if grep -qF "$START_MARK" "$rc"; then
    return 0
  fi
  printf '\n%s\n[ -f "$HOME/.local/share/omarchy-fetch-logos/shell/fastfetch.sh" ] && source "$HOME/.local/share/omarchy-fetch-logos/shell/fastfetch.sh"\n%s\n' \
    "$START_MARK" "$END_MARK" >> "$rc"
}

add_shell_hook "$HOME/.bashrc"
add_shell_hook "$HOME/.zshrc"

# Clear stale Sixel cache so new assets/code take effect immediately
rm -rf "$CACHE_DIR"

echo "Installed omarchy-fetch-logos."
if ! command -v fastfetch >/dev/null 2>&1; then
  echo "Note: install fastfetch first (Arch/CachyOS: sudo pacman -S fastfetch | Ubuntu: sudo apt install fastfetch | NixOS: pkgs.fastfetch)."
fi
if ! command -v magick >/dev/null 2>&1 && ! command -v convert >/dev/null 2>&1; then
  echo "Note: install imagemagick for Sixel logos (Arch/CachyOS: sudo pacman -S imagemagick | Ubuntu: sudo apt install imagemagick | NixOS: pkgs.imagemagick)."
fi
echo "Run 'fastfetch' (or 'fastfetch hand|ghost|noir|giant|omarchy|toggle')."
