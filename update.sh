#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ ! -d "$REPO_DIR/.git" && -f "$HOME/.local/share/omarchy-fetch-logos/repo-path" ]]; then
  REPO_DIR="$(cat "$HOME/.local/share/omarchy-fetch-logos/repo-path")"
fi

git -C "$REPO_DIR" pull --ff-only
"$REPO_DIR/install.sh"
