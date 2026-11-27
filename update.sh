#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DATA_DIR="$HOME/.local/share/fetch-logos"
if [[ ! -d "$REPO_DIR/.git" && -f "$DATA_DIR/repo-path" ]]; then
  REPO_DIR="$(cat "$DATA_DIR/repo-path")"
fi

CHECK_ONLY=0
INSTALL_ARGS=()
for arg in "$@"; do
  case "$arg" in
    --check) CHECK_ONLY=1 ;;
    -h|--help)
      echo "Usage: $0 [--check] [--force] [omarchy|arch|cachyos|nixos|ubuntu]" >&2
      exit 0
      ;;
    *) INSTALL_ARGS+=("$arg") ;;
  esac
done

if [[ ! -d "$REPO_DIR/.git" ]]; then
  echo "Error: git repository not found at $REPO_DIR." >&2
  exit 1
fi

git -C "$REPO_DIR" fetch --quiet

UPSTREAM="$(git -C "$REPO_DIR" rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null || true)"
if [[ -z "$UPSTREAM" ]]; then
  echo "Error: no upstream branch configured for $REPO_DIR." >&2
  exit 1
fi

INCOMING="$(git -C "$REPO_DIR" log --oneline "HEAD..${UPSTREAM}")"
if [[ -n "$INCOMING" ]]; then
  echo "Incoming commits from ${UPSTREAM}:"
  printf '%s\n' "$INCOMING"
else
  echo "Already up to date with ${UPSTREAM}."
fi

if [[ "$CHECK_ONLY" -eq 1 ]]; then
  if [[ -n "$INCOMING" ]]; then
    git -C "$REPO_DIR" diff --stat "HEAD..${UPSTREAM}"
  fi
  exit 0
fi

if [[ -n "$INCOMING" ]]; then
  git -C "$REPO_DIR" merge --ff-only "$UPSTREAM"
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

"$REPO_DIR/install.sh" "${INSTALL_ARGS[@]}"
