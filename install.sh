#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DATA_DIR="$HOME/.local/share/fetch-logos"
CACHE_DIR="$HOME/.cache/fetch-logos"
FF_DIR="$HOME/.config/fastfetch"
FF_CFG="$FF_DIR/config.jsonc"
FF_BAK="$FF_DIR/config.jsonc.pre-fetch-logos.bak"
FISH_FN="$HOME/.config/fish/functions/fastfetch.fish"
FISH_BAK="$HOME/.config/fish/functions/fastfetch.fish.pre-fetch-logos.bak"

START_MARK="# >>> fetch-logos >>>"
END_MARK="# <<< fetch-logos <<<"

FORCE=0
EXPLICIT_DISTRO=""

usage() {
  echo "Usage: $0 [--force] [omarchy|arch|cachyos|nixos|ubuntu]" >&2
}

for arg in "$@"; do
  case "$arg" in
    --force) FORCE=1 ;;
    -h|--help) usage; exit 0 ;;
    omarchy|arch|cachyos|nixos|ubuntu)
      if [[ -n "$EXPLICIT_DISTRO" ]]; then
        echo "Error: multiple distros specified." >&2
        usage
        exit 2
      fi
      EXPLICIT_DISTRO="$arg"
      ;;
    *)
      echo "Error: unknown argument '$arg'." >&2
      usage
      exit 2
      ;;
  esac
done

# Pre-flight checks before any file mutation
missing=()
command -v python3 >/dev/null 2>&1 || missing+=("python3")
command -v fastfetch >/dev/null 2>&1 || missing+=("fastfetch")
if [[ ${#missing[@]} -gt 0 ]]; then
  echo "Error: missing required dependencies: ${missing[*]}" >&2
  echo "Install them first:" >&2
  echo "  Arch/CachyOS: sudo pacman -S fastfetch python" >&2
  echo "  Ubuntu:       sudo apt install fastfetch python3" >&2
  echo "  NixOS:        nix-env -iA nixos.fastfetch nixos.python3" >&2
  exit 1
fi

parse_os_release_distro() {
  local f="/etc/os-release"
  [[ -r "$f" ]] || return 1
  local os_id="" id_like="" line key val
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%%#*}"
    [[ "$line" == *=* ]] || continue
    key="${line%%=*}"
    val="${line#*=}"
    val="${val%\"}"
    val="${val#\"}"
    val="${val%\'}"
    val="${val#\'}"
    val="$(printf '%s' "$val" | tr '[:upper:]' '[:lower:]')"
    case "$key" in
      ID) os_id="$val" ;;
      ID_LIKE) id_like="$val" ;;
    esac
  done < "$f"

  case "$os_id" in
    omarchy|cachyos|nixos|ubuntu|arch) echo "$os_id"; return 0 ;;
  esac
  for tok in $id_like; do
    case "$tok" in
      cachyos|nixos|ubuntu|arch) echo "$tok"; return 0 ;;
    esac
  done
  return 1
}

detect_distro() {
  if [[ -n "$EXPLICIT_DISTRO" ]]; then
    echo "$EXPLICIT_DISTRO"
    return
  fi
  if [[ -f "$DATA_DIR/distro" ]]; then
    local saved
    saved="$(tr '[:upper:]' '[:lower:]' < "$DATA_DIR/distro" | tr -d '[:space:]')"
    case "$saved" in
      omarchy|arch|cachyos|nixos|ubuntu) echo "$saved"; return ;;
    esac
  fi
  if command -v omarchy-version >/dev/null 2>&1; then
    echo "omarchy"
    return
  fi
  if parse_os_release_distro; then
    return
  fi
  echo "arch"
}

sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    python3 -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$1"
  fi
}

DISTRO="$(detect_distro)"
SRC_CFG="$REPO_DIR/config/${DISTRO}.jsonc"
if [[ ! -f "$SRC_CFG" ]]; then
  echo "Error: config not found for distro '$DISTRO' ($SRC_CFG)." >&2
  exit 1
fi

# Stage payload in temporary directory under ~/.local/share and swap cleanly
mkdir -p "$HOME/.local/share" "$FF_DIR"
STAGE_DIR="$(mktemp -d "$HOME/.local/share/.fetch-logos.stage.XXXXXX")"
OLD_DIR=""
cleanup() {
  local rc=$?
  if [[ -n "$STAGE_DIR" && -d "$STAGE_DIR" ]]; then
    rm -rf "$STAGE_DIR"
  fi
  if [[ -n "$OLD_DIR" && -d "$OLD_DIR" ]]; then
    rm -rf "$OLD_DIR"
  fi
  return "$rc"
}
trap cleanup EXIT

mkdir -p "$STAGE_DIR/assets/marks" "$STAGE_DIR/bin" "$STAGE_DIR/shell"
cp -f "$REPO_DIR/assets/"*.png "$STAGE_DIR/assets/"
cp -f "$REPO_DIR/assets/marks/"*.png "$STAGE_DIR/assets/marks/"
cp -f "$REPO_DIR/bin/pixelmark" "$STAGE_DIR/bin/pixelmark"
chmod +x "$STAGE_DIR/bin/pixelmark"
cp -f "$REPO_DIR/shell/fastfetch.sh" "$STAGE_DIR/shell/fastfetch.sh"
cp -f "$REPO_DIR/shell/fastfetch.fish" "$STAGE_DIR/shell/fastfetch.fish"
printf '%s\n' "$REPO_DIR" > "$STAGE_DIR/repo-path"
printf '%s\n' "$DISTRO" > "$STAGE_DIR/distro"

PREV_CFG_HASH=""
if [[ -f "$DATA_DIR/config.sha256" ]]; then
  PREV_CFG_HASH="$(tr -d '[:space:]' < "$DATA_DIR/config.sha256")"
  cp -f "$DATA_DIR/config.sha256" "$STAGE_DIR/config.sha256"
fi

if [[ -e "$DATA_DIR" ]]; then
  OLD_DIR="$(mktemp -d "$HOME/.local/share/.fetch-logos.old.XXXXXX")"
  rmdir "$OLD_DIR"
  mv "$DATA_DIR" "$OLD_DIR"
fi
mv "$STAGE_DIR" "$DATA_DIR"
STAGE_DIR=""
if [[ -n "$OLD_DIR" && -d "$OLD_DIR" ]]; then
  rm -rf "$OLD_DIR"
  OLD_DIR=""
fi

# Install fastfetch config without following symlinks or silently clobbering user edits
if [[ -L "$FF_CFG" ]]; then
  echo "Note: $FF_CFG is a symlink — skipped modifying it. Copy $SRC_CFG manually if desired."
elif [[ -f "$FF_CFG" ]]; then
  CUR_HASH="$(sha256_file "$FF_CFG")"
  if [[ -n "$PREV_CFG_HASH" && "$CUR_HASH" == "$PREV_CFG_HASH" ]]; then
    cp -f "$SRC_CFG" "$FF_CFG"
    sha256_file "$FF_CFG" > "$DATA_DIR/config.sha256"
  elif [[ -z "$PREV_CFG_HASH" ]] && ! grep -q "fetch-logos/bin/pixelmark" "$FF_CFG" 2>/dev/null; then
    [[ -f "$FF_BAK" ]] || cp -p "$FF_CFG" "$FF_BAK"
    cp -f "$SRC_CFG" "$FF_CFG"
    sha256_file "$FF_CFG" > "$DATA_DIR/config.sha256"
  elif [[ "$FORCE" -eq 1 ]]; then
    ts="$(date +%Y%m%d-%H%M%S)"
    cp -p "$FF_CFG" "${FF_CFG}.bak.${ts}"
    echo "Backed up modified config to ${FF_CFG}.bak.${ts}."
    cp -f "$SRC_CFG" "$FF_CFG"
    sha256_file "$FF_CFG" > "$DATA_DIR/config.sha256"
  else
    echo "Note: preserved locally modified $FF_CFG (pass --force to replace with $SRC_CFG)."
  fi
else
  cp -f "$SRC_CFG" "$FF_CFG"
  sha256_file "$FF_CFG" > "$DATA_DIR/config.sha256"
fi

# Install Fish function safely (never follow symlinks; back up custom Fish functions)
if command -v fish >/dev/null 2>&1 || [[ -d "$HOME/.config/fish" ]]; then
  if [[ -L "$FISH_FN" ]]; then
    echo "Note: $FISH_FN is a symlink — skipped modifying it. Source $DATA_DIR/shell/fastfetch.fish manually."
  else
    mkdir -p "$(dirname "$FISH_FN")"
    if [[ -f "$FISH_FN" ]] && ! grep -q "fetch-logos" "$FISH_FN" 2>/dev/null; then
      if [[ ! -f "$FISH_BAK" ]]; then
        cp -p "$FISH_FN" "$FISH_BAK"
        echo "Backed up existing Fish function to $FISH_BAK."
      else
        ts="$(date +%Y%m%d-%H%M%S)"
        cp -p "$FISH_FN" "${FISH_FN}.bak.${ts}"
        echo "Backed up existing Fish function to ${FISH_FN}.bak.${ts}."
      fi
    fi
    cp -f "$DATA_DIR/shell/fastfetch.fish" "$FISH_FN"
  fi
fi

# Hook Bash / Zsh cleanly via marked block (never touch any symlink or non-writable rc file)
add_shell_hook() {
  local rc="$1"
  if [[ -L "$rc" ]]; then
    echo "Note: $rc is a symlink — skipped modifying it. Add: source \"$DATA_DIR/shell/fastfetch.sh\""
    return 0
  fi
  [[ -f "$rc" ]] || return 0
  if [[ ! -w "$rc" ]]; then
    echo "Note: $rc is read-only — add: source \"$DATA_DIR/shell/fastfetch.sh\""
    return 0
  fi
  if grep -qF "$START_MARK" "$rc"; then
    return 0
  fi
  printf '\n%s\n[ -f "$HOME/.local/share/fetch-logos/shell/fastfetch.sh" ] && source "$HOME/.local/share/fetch-logos/shell/fastfetch.sh"\n%s\n' \
    "$START_MARK" "$END_MARK" >> "$rc"
}

add_shell_hook "$HOME/.bashrc"
add_shell_hook "$HOME/.zshrc"

# Clear stale Sixel cache so new assets/code take effect immediately
rm -rf "$CACHE_DIR"

echo "Installed fetch-logos ($DISTRO)."
if ! command -v magick >/dev/null 2>&1 && ! command -v convert >/dev/null 2>&1; then
  echo "Note: install imagemagick for Sixel logos (Arch/CachyOS: sudo pacman -S imagemagick | Ubuntu: sudo apt install imagemagick | NixOS: pkgs.imagemagick)."
fi
echo "Run 'fastfetch' (or 'fastfetch hand|ghost|noir|giant|reaper|samurai|wolf|dragon|crt|omarchy|default|toggle')."
