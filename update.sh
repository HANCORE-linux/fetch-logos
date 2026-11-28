#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DATA_DIR="$HOME/.local/share/fetch-logos"
if [[ ! -d "$REPO_DIR/.git" && -f "$DATA_DIR/repo-path" ]]; then
  REPO_DIR="$(cat "$DATA_DIR/repo-path")"
fi

CHECK_ONLY=0
AUTO_YES=0
VERIFY_SIGS=0
TARGET_TAG=""
INSTALL_ARGS=()

usage() {
  echo "Usage: $0 [--check] [--yes|-y] [--verify-signatures] [--tag <tag>] [--force] [omarchy|arch|cachyos|nixos|ubuntu]" >&2
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --check) CHECK_ONLY=1 ;;
    -y|--yes) AUTO_YES=1 ;;
    --verify-signatures) VERIFY_SIGS=1 ;;
    --tag)
      if [[ $# -lt 2 || -z "$2" ]]; then
        echo "Error: --tag requires a tag name." >&2
        usage
        exit 2
      fi
      TARGET_TAG="$2"
      shift
      ;;
    -h|--help) usage; exit 0 ;;
    *) INSTALL_ARGS+=("$1") ;;
  esac
  shift
done

if [[ ! -d "$REPO_DIR/.git" ]]; then
  echo "Error: git repository not found at $REPO_DIR." >&2
  exit 1
fi

git -C "$REPO_DIR" fetch --quiet --tags

if [[ -n "$TARGET_TAG" ]]; then
  TARGET_REF="$TARGET_TAG"
  if ! git -C "$REPO_DIR" rev-parse --verify "${TARGET_REF}^{commit}" >/dev/null 2>&1; then
    echo "Error: tag '$TARGET_TAG' not found in $REPO_DIR." >&2
    exit 1
  fi
else
  TARGET_REF="$(git -C "$REPO_DIR" rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null || true)"
  if [[ -z "$TARGET_REF" ]]; then
    echo "Error: no upstream branch configured for $REPO_DIR." >&2
    exit 1
  fi
fi

INCOMING="$(git -C "$REPO_DIR" log --oneline "HEAD..${TARGET_REF}")"
if [[ -n "$INCOMING" ]]; then
  echo "Incoming commits from ${TARGET_REF}:"
  printf '%s\n' "$INCOMING"
  git -C "$REPO_DIR" diff --stat "HEAD..${TARGET_REF}"
else
  echo "Already up to date with ${TARGET_REF}."
fi

if [[ "$CHECK_ONLY" -eq 1 ]]; then
  exit 0
fi

if [[ -n "$INCOMING" && "$VERIFY_SIGS" -eq 1 ]]; then
  if [[ -n "$TARGET_TAG" ]]; then
    git -C "$REPO_DIR" verify-tag "$TARGET_TAG" || git -C "$REPO_DIR" verify-commit "${TARGET_TAG}^{commit}"
  else
    git -C "$REPO_DIR" verify-commit "$TARGET_REF"
  fi
fi

if [[ -n "$INCOMING" && "$AUTO_YES" -eq 0 ]]; then
  if [[ -t 0 ]]; then
    printf 'Apply update and run install.sh? [y/N] '
    read -r reply
    case "$reply" in
      y|Y|yes|YES) ;;
      *)
        echo "Update cancelled."
        exit 0
        ;;
    esac
  else
    echo "Refusing to apply incoming upstream code non-interactively without --yes (run with --check to inspect first)." >&2
    exit 1
  fi
fi

ORIG_HEAD="$(git -C "$REPO_DIR" rev-parse HEAD)"
MERGED=0
if [[ -n "$INCOMING" ]]; then
  if [[ -n "$(git -C "$REPO_DIR" status --porcelain)" ]]; then
    echo "Error: repository at $REPO_DIR has uncommitted changes; aborting update." >&2
    exit 1
  fi
  git -C "$REPO_DIR" merge --ff-only "$TARGET_REF"
  MERGED=1
fi

# Preserve previously selected distro unless explicitly passed
HAS_DISTRO=0
for arg in "${INSTALL_ARGS[@]}"; do
  case "$arg" in
    omarchy|arch|cachyos|nixos|ubuntu) HAS_DISTRO=1 ;;
  esac
done
if [[ "$HAS_DISTRO" -eq 0 && -f "$DATA_DIR/distro" ]]; then
  SAVED_DISTRO="$(tr -d '[:space:]' < "$DATA_DIR/distro")"
  if [[ -n "$SAVED_DISTRO" ]]; then
    INSTALL_ARGS+=("$SAVED_DISTRO")
  fi
fi

if ! "$REPO_DIR/install.sh" "${INSTALL_ARGS[@]}"; then
  if [[ "$MERGED" -eq 1 ]]; then
    echo "Install failed — rolling back repository to ${ORIG_HEAD:0:7}." >&2
    git -C "$REPO_DIR" reset --hard "$ORIG_HEAD" >/dev/null
  fi
  exit 1
fi
