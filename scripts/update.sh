#!/bin/zsh
set -euo pipefail

project_dir=${0:A:h:h}
cd "$project_dir"

[[ -d .git ]] || { echo "Continuum must be updated from a Git clone." >&2; exit 1; }
[[ -z $(git status --porcelain) ]] || { echo "Working tree has local changes. Commit or stash them before updating." >&2; exit 1; }
current_branch=$(git branch --show-current)
[[ -n "$current_branch" ]] || { echo "Cannot update from a detached HEAD." >&2; exit 1; }

git pull --ff-only origin "$current_branch"
make test
make install
