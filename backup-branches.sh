#!/bin/bash
set -e

for branch in $(git branch --format='%(refname:short)'); do
  echo -n "Processing branch: $branch ..."
  git checkout "$branch" > /dev/null
  if git diff --quiet origin/"$branch" 2>/dev/null || ! git rev-parse origin/"$branch" 2>/dev/null; then
    echo " No changes to backup."
    continue
  fi
  git push origin "$branch":"devc-backup/$branch"
  echo " Backup complete."
done
