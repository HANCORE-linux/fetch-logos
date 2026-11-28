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
for cmd in python3 fastfetch tr grep cp mv rm mktemp date; do
  command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
done
if [[ ${#missing[@]} -gt 0 ]]; then
  echo "Error: missing required dependencies: ${missing[*]}" >&2
  echo "Install them first:" >&2
  echo "  Arch/CachyOS:  sudo pacman -S fastfetch python" >&2
  echo "  Ubuntu 26.04+: sudo apt install fastfetch python3" >&2
  echo "  Ubuntu 22.04/24.04: install fastfetch .deb from https://github.com/fastfetch-cli/fastfetch/releases" >&2
  echo "  NixOS:         nix profile install nixpkgs#fastfetch nixpkgs#python3" >&2
  exit 1
fi

if ! python3 -c 'import sys; sys.exit(0 if sys.version_info >= (3, 8) else 1)'; then
  echo "Error: python3 >= 3.8 is required." >&2
  exit 1
fi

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
    local sum _rest
    read -r sum _rest < <(sha256sum "$1")
    printf '%s\n' "$sum"
  else
    python3 -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$1"
  fi
}

# Known SHA-256 digests of previously shipped config/*.jsonc files for legacy installs lacking config.sha256
is_known_shipped_config_hash() {
  local h="$1"
  case "$h" in
    06c1ce092d309dfc0debb7c7776a47820d1de20ec44b086d3ba8d375172e21ee|\
    088992a026ac101e8fb3f87e8cc4aabbb0b70c2059f1aed379611f6ae9e9f0c0|\
    3546808508cebdaffb13e835c84f2cf1080e477add823543c16a25b040ee8f45|\
    4479e9a7f8a47045672208167ca25b5aef2e5168003b135c7a279a3352a0cf62|\
    549fb3bdb0c74741504a3973f871c9f193978ae02c9448dbc42f124115be78d6|\
    59cf4b242efa6b0836b10f3751a062ffef64cc00b7aae7045b31db2ad64aa9ad|\
    71da0ec6595d247de41bd95f2c4413e22a5a4c91d5e15cbcbb8bde9445884de9|\
    82a6e23148a357f650a87f48a9135ca90c4d1d42d5ec7043128fc40aef3e1488|\
    9916998d7c9089d487067c9db4807af3dbc6a2a74367949087a3041079b81924|\
    a39620ef6ab6d41c3e3f6e3a05e6e3f3680478a8fb44ea98eb0ead8ac40d7562|\
    aa995dd759f9dce7a5825200f64ddf95f84e36159a3c5248dd21dc7864e135f1|\
    bc17623c479a4e5fddb2610ad34a265051316e017a91edd3d6c707dbc527099c|\
    c42f3e8376ee67d0e67d1fd67622e3fc8e59a0f9c8e46f6caeaccbeb0f87a9b1|\
    d28c31200f63cc2e76036730f19c9ebd198c2d1614b79339feca9d712ec3dfb5|\
    d83c55dabc665ebbe88486ea9d9bab456aa4e7bc35baba0f516c1c0387021c36|\
    deb9fd369f0237edf403f2ec66c23e7502e97e01ace0c465caa1827dcfaab5f4|\
    e274d3bab41ee76c3f0ecefbf3783d194dab86c0a61d0cbe695fad45035e5cba|\
    e9880474dff4c567ad8b573d36866da681a5b7b6f56b229736c0f8f680ba7a6d)
      return 0
      ;;
  esac
  local cfg
  for cfg in "$REPO_DIR"/config/*.jsonc; do
    [[ -f "$cfg" ]] || continue
    if [[ "$(sha256_file "$cfg")" == "$h" ]]; then
      return 0
    fi
  done
  return 1
}

DISTRO="$(detect_distro)"
SRC_CFG="$REPO_DIR/config/${DISTRO}.jsonc"
if [[ ! -f "$SRC_CFG" ]]; then
  echo "Error: config not found for distro '$DISTRO' ($SRC_CFG)." >&2
  exit 1
fi

# Validate target file types before mutating payload
if ! has_symlink_component "$FF_CFG" && [[ -e "$FF_CFG" && ! -f "$FF_CFG" ]]; then
  echo "Error: $FF_CFG exists and is not a regular file." >&2
  exit 1
fi
if ! has_symlink_component "$FISH_FN" && [[ -e "$FISH_FN" && ! -f "$FISH_FN" ]]; then
  echo "Error: $FISH_FN exists and is not a regular file." >&2
  exit 1
fi

# Stage payload in temporary directory under ~/.local/share and swap transactionally
mkdir -p "$HOME/.local/share"
STAGE_DIR="$(mktemp -d "$HOME/.local/share/.fetch-logos.stage.XXXXXX")"
OLD_DIR=""
SWAPPED_NEW=0
INSTALL_COMMITTED=0

cleanup() {
  local rc=$?
  if [[ -n "$STAGE_DIR" && -d "$STAGE_DIR" ]]; then
    rm -rf "$STAGE_DIR"
  fi
  if [[ "$INSTALL_COMMITTED" -eq 0 ]]; then
    if [[ -n "$OLD_DIR" && -d "$OLD_DIR" ]]; then
      rm -rf "$DATA_DIR"
      mv "$OLD_DIR" "$DATA_DIR"
      OLD_DIR=""
    elif [[ "$SWAPPED_NEW" -eq 1 && -d "$DATA_DIR" ]]; then
      rm -rf "$DATA_DIR"
    fi
  elif [[ -n "$OLD_DIR" && -d "$OLD_DIR" ]]; then
    rm -rf "$OLD_DIR"
    OLD_DIR=""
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
SWAPPED_NEW=1

# Install fastfetch config without following symlinks (file or parent) or clobbering user edits
if has_symlink_component "$FF_CFG"; then
  echo "Note: $FF_CFG (or a parent directory) is a symlink — skipped modifying it. Copy $SRC_CFG manually if desired."
else
  mkdir -p "$FF_DIR"
  if [[ -f "$FF_CFG" ]]; then
    CUR_HASH="$(sha256_file "$FF_CFG")"
    if [[ -n "$PREV_CFG_HASH" && "$CUR_HASH" == "$PREV_CFG_HASH" ]]; then
      cp -f "$SRC_CFG" "$FF_CFG"
      sha256_file "$FF_CFG" > "$DATA_DIR/config.sha256"
    elif [[ -z "$PREV_CFG_HASH" ]] && is_known_shipped_config_hash "$CUR_HASH"; then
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
fi

# Install Fish function safely (never follow symlinks in path; back up custom Fish functions)
if command -v fish >/dev/null 2>&1 || [[ -d "$HOME/.config/fish" ]]; then
  if has_symlink_component "$FISH_FN"; then
    echo "Note: $FISH_FN (or a parent directory) is a symlink — skipped modifying it. Source $DATA_DIR/shell/fastfetch.fish manually."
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
  if has_symlink_component "$rc"; then
    echo "Note: $rc (or a parent directory) is a symlink — skipped modifying it. Add: source \"$DATA_DIR/shell/fastfetch.sh\""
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

# Commit transaction: remove old payload backup and clear stale Sixel cache
INSTALL_COMMITTED=1
if [[ -n "$OLD_DIR" && -d "$OLD_DIR" ]]; then
  rm -rf "$OLD_DIR"
  OLD_DIR=""
fi
rm -rf "$CACHE_DIR"

echo "Installed fetch-logos ($DISTRO)."
if ! command -v magick >/dev/null 2>&1 && ! command -v convert >/dev/null 2>&1; then
  echo "Note: install imagemagick for Sixel logos (Arch/CachyOS: sudo pacman -S imagemagick | Ubuntu: sudo apt install imagemagick | NixOS: pkgs.imagemagick)."
fi
echo "Run 'fastfetch' (or 'fastfetch -list' / 'fastfetch hand|ghost|noir|giant|reaper|samurai|wolf|dragon|crt|omarchy|default|toggle')."
