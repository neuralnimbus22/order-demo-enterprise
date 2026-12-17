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
  "This Test Workflow is kept in Git, like your workflows today.|It pulls the tests from the app repository at the pull request's commit.|Nothing in your workflows has to change."
  "Argo CD applies the workflow from Git to the cluster.|Synced and Healthy: the cluster matches main, at this commit."
  "The Testkube runner syncs the workflow up to the control plane.|Same workflow in the dashboard. Git stays the source of truth.|The banner says the runner manages it."
  "Connect the repository once, in the organization settings.|Then pick which Test Workflows run on pull requests.|No GitHub Actions job and no API key to fetch."
  "Each workflow has its own triggers.|checkout-pr runs on every pull request. It is the core check.|pr-k6, the load test, runs only when services/** changes, for the bigger changes."
  "This is GitHub's own branch rule, set once by your admin.|It says the Testkube check, checkout-pr, must pass before a merge to main.|GitHub only counts that check when it comes from the Testkube app.|Testkube posts the check. GitHub decides what blocks."
  "A developer updates the checkout test for a new order status.|The order service still answers placed.|Opening the pull request is all they do. Testkube starts on its own."
  "Testkube runs the test in the cluster, on the runner. In your setup, your own cluster.|One check per Test Workflow, named after it."
  "The check is red and required, so the merge is blocked.|Your branch rule says the Testkube check must pass.|The Testkube comment links straight to the run."
  "One click from the pull request to the run in Testkube.|The log shows the failing line: placed, not shipped.|No digging through CI logs."
  "The developer puts the test back and pushes.|Every push runs the check again. A comment with @testkube does too."
  "A new commit, so a new run, on the same runner.|The same check on the pull request updates."
  "The check is green, so the branch rule is met.|The merge is open."
  "Every pull request run stays in Testkube.|Logs and test reports for each run, in one place."
)

N=${#TITLES[@]}

# Talking points for one customer, kept out of Git in demo-notes.local (it is in .gitignore).
# Its lines: "label=For <customer>" once, then "<step>=point|point".
NOTES_FILE="demo-notes.local"; NOTES_LABEL="For this customer"; NOTES=(); DNOTES=()
if [[ -f "$NOTES_FILE" ]]; then
  while IFS= read -r line || [[ -n "$line" ]]; do
    case "$line" in
      label=*)   NOTES_LABEL="${line#label=}" ;;
      d[0-9]*=*) nk="${line%%=*}"; DNOTES[${nk#d}]="${line#*=}" ;;
      [0-9]*=*)  NOTES[${line%%=*}]="${line#*=}" ;;
    esac
  done < "$NOTES_FILE"
fi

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
    6)  browse "$RULE"
        echo "Scroll to Require status checks to pass, then Additional settings."
        echo "Point at checkout-pr, from TestkubeBot." ;;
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

# The diagram (docs/pr-check-flow.html) comes first. Enter moves it in Chrome and shows the notes,
# so the terminal keeps the keyboard. The first time, macOS asks to let the terminal control Chrome.
DIAGRAM_FILE="$PWD/docs/pr-check-flow.html"
DTITLES=(
  "What the Testkube check is"
  "Your Test Workflows live in Git"
  "Argo CD applies them to your cluster"
  "The runner syncs them up to Testkube"
  "Connect the app repository once"
  "A developer opens a pull request"
  "Testkube runs the tests in your cluster"
  "The result comes back as a check"
  "GitHub's branch rule decides the merge"
  "The whole flow"
)
DSAY=(
  "The Testkube GitHub app runs your tests on every pull request and posts the Testkube check.|The check must pass before a merge.|Testkube runs the tests. GitHub's branch rule decides the merge.|Quality Gates is a separate Testkube feature, for releases."
  "Kept in your GitOps repository, like today.|Nothing in them has to change."
  "Argo CD applies them to the cluster, the same way it deploys your services."
  "The runner watches the Test Workflow and syncs it up to the control plane.|The runner opens the connection: gRPC on 443, no inbound ports.|Git stays the source of truth."
  "Install the Testkube GitHub app on the repository, once.|Then pick which Test Workflows run on pull requests."
  "GitHub tells Testkube through the app.|No GitHub Actions job and no API key to fetch."
  "The control plane asks the runner to run the workflow.|The tests run as a Kubernetes Job, at the pull request's commit, against your services."
  "Results go back to Testkube.|One check per Test Workflow on the pull request, with a link to the run."
  "Your rule says the Testkube check must pass.|Red keeps the merge blocked. Green opens it."
  "Git, Argo CD and GitHub stay as they are.|Testkube runs the tests and reports back.|Now let's see it live."
)
DN=${#DTITLES[@]}

diagram_show() {
  local url="file://$DIAGRAM_FILE#$1" res=""
  if [[ -n "${NO_BROWSER:-}" ]]; then printf '%sDiagram at step %s%s\n' "$D" "$1" "$R"; return 0; fi
  res=$(osascript - "$url" 2>/dev/null <<'OSA'
on run argv
  set u to item 1 of argv
  tell application "Google Chrome"
    repeat with w in windows
      repeat with t in tabs of w
        if (URL of t) contains "pr-check-flow.html" then
          set URL of t to u
          return "ok"
        end if
      end repeat
    end repeat
  end tell
  return "none"
end run
OSA
) || true
  [[ "$res" == "ok" ]] && return 0
  if [[ "$res" == "none" || ! -f "$STATE/diagram-open" ]]; then
    open -a "Google Chrome" "$url" >/dev/null 2>&1 || open "$url" >/dev/null 2>&1 || true
    touch "$STATE/diagram-open"
  else
    printf '%sThe terminal could not move the diagram. Click Next on the page.%s\n' "$Y" "$R"
  fi
}

print_points() {
  local points p
  IFS='|' read -r -a points <<< "$1"
  for p in "${points[@]}"; do printf '  - %s\n' "$p"; done
}

screen() {
  local i=$1 j note
  clear
  if (( i <= DN )); then
    printf '%sDiagram %d of %d%s   %s%s%s\n\n' "$D" "$i" "$DN" "$R" "$B" "${DTITLES[$((i - 1))]}" "$R"
    diagram_show "$i"
    printf '\n%sSay:%s\n' "$C" "$R"; print_points "${DSAY[$((i - 1))]}"
    note="${DNOTES[$i]:-}"
  else
    j=$((i - DN))
    printf '%sStep %d of %d%s   %s%s%s\n\n' "$D" "$j" "$N" "$R" "$B" "${TITLES[$((j - 1))]}" "$R"
    act "$j" || printf '\n%sThis step had a problem (see above). Press r to run it again.%s\n' "$Y" "$R"
    printf '\n%sSay:%s\n' "$C" "$R"; print_points "${SAY[$((j - 1))]}"
    note="${NOTES[$j]:-}"
  fi
  if [[ -n "$note" ]]; then
    printf '\n%s%s:%s\n' "$Y" "$NOTES_LABEL" "$R"; print_points "$note"
  fi
}

T=$((DN + N))
if [[ -z "${1:-}" ]]; then
  i=1
elif [[ "$1" =~ ^[0-9]+$ ]] && (( $1 >= 1 && $1 <= N )); then
  i=$(( $1 + DN ))
else
  echo "Pick a demo step from 1 to $N, for example: just start 9. Plain just start begins with the diagram."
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
      if (( i < T )); then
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
