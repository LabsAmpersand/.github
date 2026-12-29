#!/usr/bin/env bash
# Gives repos in the org the shared checks and turns on GitHub's free security features. Safe to run again.
#   scripts/protect.sh              every repo in the org
#   scripts/protect.sh my-app       only this one
#   scripts/protect.sh --require my-app    also: nothing gets into main unless the checks pass (public repos)
#   scripts/protect.sh --dry-run    say what would change, change nothing
# Needs the GitHub command line tool, signed in as an owner of the org.
set -euo pipefail
ORG=${ORG:-LabsAmpersand} REQUIRE=0 DRY=0 repos=()
for a in "$@"; do case "$a" in --require) REQUIRE=1 ;; --dry-run) DRY=1 ;; -*) sed -n '2,7p' "$0"; exit 1 ;; *) repos+=("$a") ;; esac; done
here=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
if [ ${#repos[@]} = 0 ]; then mapfile -t repos < <(gh api --paginate "orgs/$ORG/repos" --jq '.[] | select(.archived | not) | .name'); fi

# do_it "what it is" METHOD path [json]
do_it() {
  local what=$1 method=$2 path=$3 body=${4:-} out
  if [ "$DRY" = 1 ]; then echo "  would: $what"; return 0; fi
  if out=$(if [ -n "$body" ]; then gh api -X "$method" "$path" --input - <<<"$body"; else gh api -X "$method" "$path"; fi 2>&1); then echo "  done: $what"
  else echo "  NOT DONE: $what ($(grep -oE '"message": ?"[^"]*"' <<<"$out" | head -1 | cut -d'"' -f4))"; fi
}

for r in "${repos[@]}"; do
  p=repos/$ORG/$r; IFS=$'\t' read -r vis main < <(gh api "$p" --jq '[.visibility, .default_branch] | @tsv')
  echo "$r ($vis)"
  do_it "warn about packages with known holes" PUT "$p/vulnerability-alerts"
  do_it "open fixes for them by itself" PUT "$p/automated-security-fixes"
  do_it "workflows can only read by default" PUT "$p/actions/permissions/workflow" '{"default_workflow_permissions":"read","can_approve_pull_request_reviews":false}'
  if [ "$vis" = public ]; then
    do_it "look for leaked keys, and block pushes that contain one" PATCH "$p" '{"security_and_analysis":{"secret_scanning":{"status":"enabled"},"secret_scanning_push_protection":{"status":"enabled"}}}'
    do_it "private way to report a security problem" PUT "$p/private-vulnerability-reporting"
    do_it "CodeQL, which reads the code for security mistakes" PATCH "$p/code-scanning/default-setup" '{"state":"configured"}'
    rules='{"type":"deletion"},{"type":"non_fast_forward"}'
    if [ "$REQUIRE" = 1 ]; then rules+=',{"type":"pull_request","parameters":{"required_approving_review_count":0,"dismiss_stale_reviews_on_push":false,"require_code_owner_review":false,"require_last_push_approval":false,"required_review_thread_resolution":false}},{"type":"required_status_checks","parameters":{"strict_required_status_checks_policy":false,"required_status_checks":[{"context":"checks / All checks"}]}}'; fi
    body='{"name":"Protect main","target":"branch","enforcement":"active","conditions":{"ref_name":{"include":["~DEFAULT_BRANCH"],"exclude":[]}},"rules":['$rules']}'
    id=$(gh api "$p/rulesets" --jq '.[] | select(.name == "Protect main") | .id' | head -1)
    if [ -z "$id" ]; then do_it "main cannot be deleted or have its history rewritten" POST "$p/rulesets" "$body"
    elif [ "$REQUIRE" = 1 ]; then do_it "main only takes pull requests that pass" PUT "$p/rulesets/$id" "$body"; fi
  else
    echo "  skipped: key scanning by GitHub, CodeQL and branch rules (not on the free plan for private repos)"
  fi
  if [ "$r" = .github ]; then continue; fi
  if ! gh api "$p/git/ref/heads/$main" --silent 2>/dev/null; then echo "  empty repo: run this again after the first commit"; continue; fi

  # the checks themselves, as a pull request
  if gh api "$p/contents/.github/workflows/checks.yml?ref=$main" --silent 2>/dev/null; then echo "  has the checks already"; continue; fi
  if gh api "$p/git/ref/heads/add-checks" --silent 2>/dev/null; then echo "  the pull request with the checks is waiting to be merged"; continue; fi
  if [ "$DRY" = 1 ]; then echo "  would: open a pull request that adds the checks"; continue; fi
  files=$(gh api "$p/git/trees/$main?recursive=1" --jq '.tree[].path' | grep -vE '(^|/)(node_modules|vendor|build)/')
  bot='version: 2
updates:'
  add() { bot+=$'\n'"  - package-ecosystem: $1"$'\n'"    directory: \"$2\""$'\n'"    schedule:"$'\n'"      interval: monthly"$'\n'"    cooldown:"$'\n'"      default-days: 7"$'\n'"    groups:"$'\n'"      all:"$'\n'"        patterns: [\"*\"]"; }
  add github-actions /
  for pair in 'npm:package\.json' 'pip:(requirements\.txt|pyproject\.toml)' 'cargo:Cargo\.lock' 'pub:pubspec\.yaml' 'gradle:settings\.gradle(\.kts)?'; do
    while read -r f; do if [ -n "$f" ]; then d=$(dirname "$f"); [ "$d" = . ] && d=''; add "${pair%%:*}" "/$d"; fi; done < <(grep -E "(^|/)${pair#*:}\$" <<<"$files" | sort -u -t/ -k1,9 || true)
  done
  sha=$(gh api "$p/git/ref/heads/$main" --jq .object.sha)
  do_it "new branch for the checks" POST "$p/git/refs" "{\"ref\":\"refs/heads/add-checks\",\"sha\":\"$sha\"}"
  put() { do_it "add $1" PUT "$p/contents/$1" "$(jq -n --arg m "Add $(basename "$1")" --arg c "$(base64 -w0 <<<"$2")" '{message: $m, content: $c, branch: "add-checks"}')"; }
  put .github/workflows/checks.yml "$(sed "s/\$default-branch/$main/" "$here/workflow-templates/checks.yml")"
  if ! grep -qE '^\.github/dependabot\.ya?ml$' <<<"$files"; then put .github/dependabot.yml "$bot"; fi
  gh pr create -R "$ORG/$r" -H add-checks -B "$main" -t "Add checks" -b "Runs the shared checks from the .github repo on every change, and updates packages once a month."
done
