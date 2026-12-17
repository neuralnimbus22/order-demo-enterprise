# The demo: a Test Workflow kept in a GitOps repository (order-demo-gitops),
# applied by Argo CD, and run on every pull request in this repository by the
# Testkube GitHub app. See testkube/github-app/README.md.
# Run from the repository root on a Mac. `just tools` checks what it needs.

set shell := ["bash", "-euo", "pipefail", "-c"]

ctx       := env_var_or_default("KUBE_CONTEXT", "default")
repo      := "neuralnimbus22/order-demo-enterprise"
gitops    := "neuralnimbus22/order-demo-gitops"
wf        := "checkout-pr"
app       := "order-demo-workflows"
branch    := "feature/checkout-order-status"
tmp       := "/tmp/order-demo-pr"
dashboard := "https://app.testkube.io/organization/tkcorg_b5ace2135f138dc8/environment/tkcenv_362177294460621a/dashboard"

# list the steps, in demo order
default:
    @just --list --unsorted

# the whole demo, one screen per step: Enter next, b back, q quit (just start 9 begins at step 9)
start step="1":
    @bash scripts/present.sh {{step}}

# 1. the Test Workflow, as it sits in the GitOps repository
workflow:
    @curl -fsSL https://raw.githubusercontent.com/{{gitops}}/main/workflows/{{wf}}.yaml

# 2. Argo CD's app: in sync with main, and healthy
argo:
    kubectl --context {{ctx}} -n argocd get application {{app}} -o custom-columns='APP:.metadata.name,SYNC:.status.sync.status,HEALTH:.status.health.status,COMMIT:.status.sync.revision'

# 3. the same workflow in the cluster, then in Testkube
synced:
    kubectl --context {{ctx}} -n testkube get testworkflow {{wf}}
    testkube get testworkflow {{wf}}
    @echo "Dashboard: {{dashboard}}/test-workflows/{{wf}}"

# 4. open a pull request that breaks the checkout test
pr:
    git fetch origin main
    git worktree add -b {{branch}} {{tmp}} origin/main
    perl -pi -e 's/get\("status"\) == "placed"/get("status") == "shipped"/' {{tmp}}/tests/checkout/test_checkout_journey.py
    git -C {{tmp}} commit -m "Checkout test: expect shipped right after an order is placed" -- tests/checkout/test_checkout_journey.py
    git -C {{tmp}} push -u origin {{branch}}
    gh pr create --repo {{repo}} --base main --head {{branch}} --title "Checkout test: expect shipped right after an order is placed" --body "Demo change. The order service answers placed, so the checkout test fails and the Testkube check goes red."
    gh pr view {{branch}} --repo {{repo}} --web

# 5. watch the Testkube check on the pull request (waits for it to start)
checks:
    @sleep 5
    @echo "Waiting for the Testkube check to start..."
    @for i in $(seq 1 60); do out=$(gh pr checks {{branch}} --repo {{repo}} 2>/dev/null || true); if [ -n "$out" ]; then exit 0; fi; sleep 3; done; echo "No Testkube check after 3 minutes. Open Event history in Testkube."; exit 1
    -gh pr checks {{branch}} --repo {{repo}} --watch --interval 5

# 6. run the tests again from the pull request, with a comment
rerun:
    gh pr comment {{branch}} --repo {{repo}} --body "@testkube"

# 7. push the fix, so the check goes green
fix:
    git -C {{tmp}} revert --no-edit HEAD
    git -C {{tmp}} push

# close the demo pull request and clean up
reset:
    -gh pr close {{branch}} --repo {{repo}} --delete-branch
    @git push -q origin --delete {{branch}} 2>/dev/null || true
    @gh pr close demo/expect-shipped --repo {{repo}} --delete-branch >/dev/null 2>&1 || true
    -git worktree remove --force {{tmp}}
    -git branch -D {{branch}}
    @git branch -D demo/expect-shipped >/dev/null 2>&1 || true
    @rm -rf .demo-state

# ask Argo CD to read the GitOps repository now, instead of within 3 minutes
argo-refresh:
    kubectl --context {{ctx}} -n argocd annotate application {{app}} argocd.argoproj.io/refresh=normal --overwrite

# check the tools this demo needs
tools:
    @for t in just gh kubectl testkube curl; do if command -v "$t" >/dev/null; then echo "ok       $t"; else echo "missing  $t"; fi; done
    gh auth status
    kubectl --context {{ctx}} --request-timeout=10s -n argocd get application {{app}}
    testkube get testworkflow {{wf}} >/dev/null && echo "ok       the Testkube CLI sees {{wf}}"
