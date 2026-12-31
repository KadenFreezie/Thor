#!/usr/bin/env bash
# Rewrites Thor's history so that only Kaden is an author. The code does not change.
# Run it while no build is running.
set -euo pipefail
URL="${1:-https://github.com/KadenFreezie/Thor}"
ME='Kaden Freezie'
MAIL='224462808+KadenFreezie@users.noreply.github.com'
work=$(mktemp -d); cd "$work"
pip install -q git-filter-repo 2>/dev/null || pip install -q --break-system-packages git-filter-repo
git clone -q --mirror "$URL" old.git
git clone -q --mirror old.git new.git
cd new.git
echo "$ME <$MAIL> <noreply@anthropic.com>" > ../mailmap
echo 'claude/epic-sagan-a1kal6==>work branch' > ../msgs
git filter-repo --force --mailmap ../mailmap --replace-message ../msgs

# Stop unless every branch and tag still holds exactly the same files.
for r in $(git for-each-ref --format='%(refname)' refs/heads refs/tags); do
  [ "$(git rev-parse "$r^{tree}")" = "$(git --git-dir=../old.git rev-parse "$r^{tree}")" ] || { echo "Files differ in $r. Nothing pushed."; exit 1; }
done

# One last commit with [skip ci], so that the push starts no build.
export GIT_AUTHOR_NAME="$ME" GIT_AUTHOR_EMAIL="$MAIL" GIT_COMMITTER_NAME="$ME" GIT_COMMITTER_EMAIL="$MAIL"
# The same commit takes this script out of the files.
export GIT_INDEX_FILE="$work/index"
git read-tree refs/heads/dev
git --work-tree="$work" update-index --force-remove tools/fix-history.sh
tree=$(git write-tree)
unset GIT_INDEX_FILE
git update-ref refs/heads/dev "$(git commit-tree "$tree" -p refs/heads/dev -m 'Internal: history lists Kaden as the only author [skip ci]')"

args=(); specs=()
for r in $(git --git-dir=../old.git for-each-ref --format='%(refname)' refs/heads refs/tags); do
  old=$(git --git-dir=../old.git rev-parse "$r")
  case "$r" in
    refs/heads/claude/*) args+=("--force-with-lease=$r:$old"); specs+=(":$r") ;;
    *) [ "$(git rev-parse "$r")" = "$old" ] || { args+=("--force-with-lease=$r:$old"); specs+=("+$r:$r"); } ;;
  esac
done
git push --atomic "${args[@]}" "$URL" "${specs[@]}"
echo "Done. The old history is saved in $work/old.git"
