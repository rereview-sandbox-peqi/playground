#!/usr/bin/env bash
# Sandbox helper for the re-review bot (run by .github/workflows/sandbox-pr.yml).
# open: new demo PR · push-fix: new commit in the latest demo PR ·
# force-push: rebase the latest demo PR on main, squash and force-push it ·
# re-request: re-request review from everyone who reviewed the latest demo PR (the author's ↻).
set -euo pipefail
git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"

find_latest() {
  read -r pr branch < <(gh pr list --state open --limit 100 --json number,headRefName \
    --jq '[.[] | select(.headRefName | startswith("demo/"))] | max_by(.number) // empty | "\(.number) \(.headRefName)"') || true
  if [ -z "${pr:-}" ]; then
    echo "::error::No open demo PR. Run this workflow with step=open first."
    exit 1
  fi
}

checkout_latest() {
  find_latest
  git switch "$branch"
  file="$(git diff --name-only origin/main...HEAD | grep 'upload\.ts$' | head -n1)"
}

case "${1:-}" in
  open)
    stamp="$(date -u +%Y%m%d-%H%M%S)"
    branch="demo/$stamp"
    file="src/$stamp/upload.ts"
    git switch -c "$branch"
    mkdir -p "$(dirname "$file")"
    cp .github/sandbox/upload.ts "$file"
    git add "$file"
    git commit -m "Add upload helper"
    git push origin "$branch"
    gh pr create --base main --head "$branch" --title "Add upload helper ($stamp)" \
      --body "Demo PR by the sandbox workflow. Approve it, run the workflow with step=push-fix, then step=re-request or comment /notify-reviewers."
    ;;
  push-fix)
    checkout_latest
    if ! grep -q 'res.ok' "$file"; then
      sed -i 's|^\(\s*\)const res = await fetch(endpoint, { method: "POST", body: file });|&\n\1if (!res.ok) throw new Error(`upload failed: ${res.status}`);|' "$file"
      msg="Check the response status"
    else
      n="$(grep -oP 'MAX_UPLOAD_MB = \K[0-9]+' "$file")"
      sed -i "s/MAX_UPLOAD_MB = $n;/MAX_UPLOAD_MB = $((n + 5));/" "$file"
      msg="Raise the upload limit to $((n + 5)) MB"
    fi
    git commit -am "$msg"
    git push origin "$branch"
    ;;
  force-push)
    checkout_latest
    git rebase origin/main
    git reset --soft "$(git merge-base origin/main HEAD)"
    n="$(grep -oP 'RETRIES = \K[0-9]+' "$file")"
    sed -i "s/RETRIES = $n;/RETRIES = $((n + 1));/" "$file"
    git add -A
    git commit -m "Add upload helper (rebased and squashed)"
    git push --force-with-lease origin "$branch"
    ;;
  re-request)
    find_latest
    args=() logins=()
    for login in $(gh api "repos/$GITHUB_REPOSITORY/pulls/$pr/reviews" --paginate \
      --jq '.[] | select(.user.type == "User") | .user.login' | sort -u); do
      args+=(-f "reviewers[]=$login") logins+=("$login")
    done
    if [ ${#args[@]} -eq 0 ]; then
      echo "::error::Nobody has reviewed PR #$pr yet. Review it first."
      exit 1
    fi
    gh api -X POST "repos/$GITHUB_REPOSITORY/pulls/$pr/requested_reviewers" "${args[@]}" --silent
    echo "Re-requested review on PR #$pr from: ${logins[*]}"
    ;;
  *)
    echo "::error::Unknown step: ${1:-}"
    exit 1
    ;;
esac
