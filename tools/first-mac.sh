#!/bin/bash
# Waits until one of the Macs in .github/workflows/build.yml has finished the app, and says which. For the release job.
set -uo pipefail
while true; do
  # One line for each Mac: its name, how far it is and how it ended.
  macs=$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID/jobs?per_page=50" \
    --jq '.jobs[] | select(.name | startswith("Mac (")) | [.name, .status, .conclusion // "-"] | @tsv') || macs=""
  kind=$(sed -n 's/^Mac (\(.*\))\tcompleted\tsuccess$/\1/p' <<< "$macs" | head -1)
  if [ -n "$kind" ]; then
    echo "The $kind Mac was first"
    echo "kind=$kind" >> "$GITHUB_OUTPUT"
    exit 0
  fi
  if [ -n "$macs" ] && ! grep -qv $'\tcompleted\t' <<< "$macs"; then
    echo "$macs"
    if grep -q $'\tfailure$' <<< "$macs"; then echo "::error::The app didn't compile"; else
      # retry.yml looks for these words, GitHub's own, and puts the build back in line.
      echo "::error::Both Macs were not acquired by Runner in time"
    fi
    exit 1
  fi
  sleep "${PAUSE:-15}"
done
