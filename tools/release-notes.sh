#!/bin/bash
# The release notes: the commits up to $2 since the release $1, for GitHub, for Discord, which posts them, and for Thor.
# Thor shows only the lines that start with "- " in Settings > What's New, see Core/NewVersion.swift. So what a viewer
# wouldn't notice, the commits that start with "Internal", stands below with "* ", which looks the same on GitHub.
set -euo pipefail
# Taken out again before anyone had it.
gone='TMDB key takes a key of your own\|hide and rename groups and channels from your phone'
# By date rather than by ancestry: tags from before 4.0 aren't part of today's history.
since=$([ -n "$1" ] && git log -1 --format=%ct "$1" || echo 0)
all=$(git log --no-merges --format='%ct %s' "$2" | awk -v s="$since" '$1 > s' | cut -d' ' -f2- | sed -E 's/ *\[skip ci\]//' | grep -v -e "$gone" || true)
news=$(grep -v '^Internal' <<< "$all" | grep . | sed -n "1,${3:-30}p" | sed 's/^/- /' || true)
inside=$(sed -nE 's/^Internal:? *(.)/* \u\1/p' <<< "$all" | sed -n '1,15p')
echo "## What's new"
echo
if [ -n "$news" ]; then echo "$news"; else echo "Nothing you would notice on the TV this time."; fi
if [ -n "$inside" ]; then printf '\n## Behind the scenes\n\n%s\n' "$inside"; fi
if [ -n "$1" ]; then printf '\n[Every change since %s](https://github.com/%s/compare/%s...%s)\n' "$1" "${GITHUB_REPOSITORY:-KadenFreezie/Thor}" "$1" "$2"; fi
