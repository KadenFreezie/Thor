#!/bin/bash
# The release notes: the commits up to $2 since the release $1. Thor shows these lines in Settings > What's New.
# Commits that start with "Internal" stay out of them.
set -euo pipefail
# By date rather than by ancestry: tags from before 4.0 aren't part of today's history.
since=$([ -n "$1" ] && git log -1 --format=%ct "$1" || echo 0)
git log --no-merges --format='%ct - %s' "$2" | awk -v s="$since" '$1 > s' | cut -d' ' -f2- | grep -v '^- Internal' | head -"${3:-30}" || true
