#!/bin/bash
# Review-gated updates. Never merges on its own.
#   deploy/update.sh check          fetch upstream, list new releases + changed files
#   deploy/update.sh diff <tag>     full diff from the current pin to <tag> (for review)
#   deploy/update.sh apply <tag>    merge <tag> into local, rebuild, restart (after review)
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.local/opt/node/bin:$PATH" HUSKY=0
PIN=$(git describe --tags --abbrev=0 local)
case "${1:-check}" in
  check)
    git fetch --tags --quiet upstream
    echo "Pinned at: $PIN"
    NEW=$(git tag --sort=v:refname --contains "$PIN" | grep -v "^$PIN\$" || true)
    [ -z "$NEW" ] && { echo "No newer releases."; exit 0; }
    echo "Newer releases:"; echo "$NEW" | sed 's/^/  /'
    LATEST=$(echo "$NEW" | tail -1)
    echo; echo "Changed since $PIN -> $LATEST:"; git diff --stat "$PIN" "$LATEST" | tail -40
    echo; echo "Watch: dependency changes (package-lock), install scripts, auth, IS_PLATFORM, outbound URLs."
    git diff "$PIN" "$LATEST" -- package.json | grep -E '^[+-] ' || true ;;
  diff)  git diff "$PIN" "${2:?tag}" ;;
  apply)
    TAG=${2:?tag}
    git merge --no-edit "$TAG"
    npm ci --no-audit --no-fund
    npm run build
    systemctl --user restart cloudcli
    echo "Now on $TAG. Push the fork with: git push origin local" ;;
  *) echo "usage: $0 check | diff <tag> | apply <tag>"; exit 2 ;;
esac
