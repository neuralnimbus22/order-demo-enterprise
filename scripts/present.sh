#!/usr/bin/env bash
# The demo, one screen per step. Started by `just start` (or `just start 9` to begin at step 9).
#   Enter or right arrow  next step
#   b or left arrow       back one step
#   r                     run this step again
#   q                     stop
# Steps that change something (open the pull request, push the fix) run once. Going back to
# them shows the result instead of doing it again. `just reset` clears that, after the call.
# Edit the words under "Say" in SAY below, so the cues are in your own words.

set -uo pipefail

REPO="neuralnimbus22/order-demo-enterprise"
BRANCH="feature/checkout-order-status"
TK="https://app.testkube.io/organization/tkcorg_b5ace2135f138dc8/environment/tkcenv_362177294460621a/dashboard"
GITOPS_FILE="https://github.com/neuralnimbus22/order-demo-gitops/blob/main/workflows/checkout-pr.yaml"
RULE="https://github.com/neuralnimbus22/order-demo-enterprise/settings/rules/29760300"
STATE=".demo-state"
mkdir -p "$STATE"

if [[ -t 1 ]]; then
  B=$'\033[1m'; D=$'\033[2m'; C=$'\033[36m'; G=$'\033[32m'; Y=$'\033[33m'; R=$'\033[0m'
else
  B=''; D=''; C=''; G=''; Y=''; R=''
fi

TITLES=(
  "The Test Workflow lives in the GitOps repo"
  "Argo CD keeps the cluster in sync with Git"
  "The same workflow in Testkube"
  "Connect the repository once, pick the workflows"
  "Each workflow has its own triggers"
  "GitHub decides what blocks a merge"
  "A developer opens a pull request"
  "Testkube runs the test in the cluster"
  "The merge is blocked"
  "One click to the run in Testkube"
  "The developer pushes a fix"
  "Testkube runs the test again"
  "Green, and the merge is open"
  "Every pull request run stays in Testkube"
)

SAY=(
  "Lives in Git, like your workflows today."
  "Argo CD applied it. Synced, healthy."
  "Same workflow in Testkube. The runner keeps it in sync."
  "Connect the repo once. Pick which workflows run on PRs."
  "Own triggers per workflow. Load test only when services change."
  "GitHub decides what blocks. checkout-pr is required."
  "A developer updates the checkout test for a new order status."
  "Runs in our cluster. One check per workflow."
  "Red and required. Merge blocked. The comment links the run."
  "One click to the run. The log shows the failing line."
  "The developer fixes it and pushes."
  "Testkube runs it again on the new commit."
  "Green. The merge is open."
  "Every PR run stays in Testkube, tagged with its PR."
)

N=${#TITLES[@]}

browse() {
  printf '%sOpening %s%s\n' "$D" "$1" "$R"
  [[ -n "${NO_BROWSER:-}" ]] || open "$1" >/dev/null 2>&1 || true
}

pr_state() { gh pr view "$BRANCH" --repo "$REPO" --json state -q .state 2>/dev/null || true; }
pr_url()   { gh pr view "$BRANCH" --repo "$REPO" --json url -q .url 2>/dev/null || true; }

browse_pr() {
  local url
  url=$(pr_url)
  if [[ -n "$url" ]]; then browse "$url"; else printf '%sNo demo pull request yet. Go to step 7.%s\n' "$Y" "$R"; fi
}

open_pr() {
  if [[ "$(pr_state)" == "OPEN" ]]; then
    echo "The demo pull request is already open."
    browse_pr
    return 0
  fi
  # Leftovers from an earlier run would stop `just pr`, so clear them first.
  if [[ -d /tmp/order-demo-pr ]] || git show-ref --quiet "refs/heads/$BRANCH"; then
    just reset >/dev/null 2>&1 || true
  fi
  rm -f "$STATE/fixed"
  just pr
}

push_fix() {
  if [[ -f "$STATE/fixed" ]]; then
    echo "The fix is already pushed."
    browse_pr
    return 0
  fi
  just fix && touch "$STATE/fixed"
}

act() {
  case $1 in
    1)  just workflow; browse "$GITOPS_FILE" ;;
    2)  just argo ;;
    3)  just synced; browse "$TK/test-workflows/checkout-pr/settings/definition" ;;
    4)  browse "$TK/github/1253833549/settings/connected-workflows" ;;
    5)  browse "$TK/github/1253833549/settings/connected-workflows"
        echo "In the browser: the menu on the pr-k6 row, then Edit triggers."
        echo "Show Paths: services/**. Then Cancel." ;;
    6)  browse "$RULE" ;;
    7)  open_pr ;;
    8)  just checks ;;
    9)  browse_pr ;;
    10) browse "$TK/test-workflows/checkout-pr/executions"
        echo "Click the newest run. The failing step shows: assert 'placed' == 'shipped'." ;;
    11) push_fix ;;
    12) just checks ;;
    13) browse_pr ;;
    14) browse "$TK/test-workflows/checkout-pr/executions" ;;
  esac
}

screen() {
  local i=$1
  clear
  printf '%sStep %d of %d%s   %s%s%s\n\n' "$D" "$i" "$N" "$R" "$B" "${TITLES[$((i - 1))]}" "$R"
  act "$i" || printf '\n%sThis step had a problem (see above). Press r to run it again.%s\n' "$Y" "$R"
  printf '\n%sSay:%s %s\n' "$C" "$R" "${SAY[$((i - 1))]}"
}

i=${1:-1}
if ! [[ "$i" =~ ^[0-9]+$ ]] || (( i < 1 || i > N )); then
  echo "Pick a step from 1 to $N, for example: just start 9"
  exit 1
fi

screen "$i"
while true; do
  printf '\n%s[Enter] next   [b] back   [r] again   [q] quit%s ' "$D" "$R"
  IFS= read -rsn1 k </dev/tty || exit 0
  if [[ "$k" == $'\e' ]]; then
    k2=''
    IFS= read -rsn2 -t 1 k2 </dev/tty || true
    case "$k2" in
      "[C") k="" ;;
      "[D") k="b" ;;
      *)    k="?" ;;
    esac
  fi
  case "$k" in
    "")
      if (( i < N )); then
        i=$((i + 1)); screen "$i"
      else
        printf '\n\n%sThat was the last step. After the call: just reset%s\n' "$G" "$R"
        exit 0
      fi ;;
    b|B) if (( i > 1 )); then i=$((i - 1)); screen "$i"; fi ;;
    r|R) screen "$i" ;;
    q|Q) echo; exit 0 ;;
  esac
done
