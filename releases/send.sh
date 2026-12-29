#!/usr/bin/env bash
# Sends one practice release the way a team would, through a pull request. Usage: releases/send.sh 2-errors
# Each one starts from the same code, the commit you tagged "start", so they don't pile up on each other.
set -euo pipefail
name=$1
git switch -q main && git pull -q
git switch -q -C "$name"
git rm -rqf app tests && git checkout -q start -- app tests
git apply --index "releases/$name.patch"
git commit -qm "Practice release $name"
git push -qf -u origin "$name"
gh pr create --title "Practice release $name" --body "See releases/$name.patch"
until gh pr checks "$name" --required --watch; do
  # No checks yet just means GitHub hasn't started them. A real failure should stop us.
  said=$(gh pr checks "$name" --required 2>&1 || true)
  if [[ "$said" == *$'\tfail'* ]]; then echo "The tests failed, so this one stays unmerged"; exit 1; fi
  sleep 5
done
gh pr merge "$name" --squash --delete-branch
git switch -q main && git pull -q
echo "Merged. Follow it with gh run watch"
