# testkube/github-app/

> **Testkube feature:** GitHub (Advanced GitHub Integration) · [docs](https://docs.testkube.io/articles/git-integration) · in the dashboard under Integrations, Git Integration
>
> **What it does:** It connects a GitHub repository to a Testkube environment, so pull request activity runs your Test Workflows and the results post back on the pull request as a check.
>
> **The ask:** Run the tests on every pull request, with the result on the pull request, while the workflows stay in a GitOps repository. The workflow `checkout-journey` lives in the GitOps repository, and Argo CD keeps it in Testkube. This repository is connected to the app, so each pull request runs `checkout-journey` on the pull request's own code and gets one check and one comment back.
>
> **See it:** [the workflow, in the GitOps repository](https://github.com/neuralnimbus22/order-demo-gitops/blob/main/workflows/checkout-journey.yaml) · [the test it runs](../../tests/checkout/) · [the demo steps](../../justfile)

## Where each piece lives

| Piece | Where |
|---|---|
| The Test Workflow `checkout-journey` | `workflows/checkout-journey.yaml` in [order-demo-gitops](https://github.com/neuralnimbus22/order-demo-gitops) |
| The Argo CD app `order-demo-workflows` | Namespace `argocd` in the cluster. It applies `workflows/` from `main` of order-demo-gitops into namespace `testkube` |
| The runner with GitOps turned on | Namespace `testkube`. It copies each workflow there into Testkube |
| The test code | `tests/checkout/` in this repository |
| The connection to the GitHub app | Testkube dashboard, Integrations, Git Integration: this repository, with `checkout-journey` attached |

## How a pull request runs its tests

1. A pull request is opened in this repository, or gets a new commit.
2. The Testkube GitHub app runs `checkout-journey` and sets `revision` to the pull request's head, so the test code comes from the pull request.
3. The test runs on the runner in the cluster, against the services in `order-demo`.
4. The result comes back to the pull request as one check and one comment. When a test fails, the comment can include an AI summary of the failure.
5. A new comment with `@testkube` runs the tests again.

This repository also starts `pr-suite` for each pull request through Flux (see [`../pr-checks/`](../pr-checks/)). The two run side by side and do not depend on each other.

## Set it up once

1. Merge `checkout-journey` into `main` of order-demo-gitops. Argo CD applies it, and the runner copies it into Testkube.
2. In the Testkube dashboard, open Integrations, Git Integration. Connect this repository and attach `checkout-journey`. The Testkube GitHub app needs access to this repository.

## Values and where they come from

| Value | Where it comes from |
|---|---|
| `revision` | Set by the GitHub app: `refs/pull/<number>/head` on a pull request. Without the app it stays `main` |
| `PR_NUMBER` | Set by the GitHub app. It becomes the `pr` tag on each run |
| Namespace `testkube` | The Argo CD app's destination, and where the runner with GitOps turned on watches |
| `testkube-runner` | The runner's name in Testkube. `execution.target` in the workflow pins every run to it |
| The `argocd.argoproj.io` annotations on the job and pod | Testkube's [Argo CD guide](https://docs.testkube.io/articles/argocd-integration): they stop Argo CD from deleting the Job and Pod of a run that is still going |

## The demo, step by step

The `justfile` at the repository root runs the demo from a Mac. `just` lists the steps in order:

| Step | What it shows |
|---|---|
| `just workflow` | The Test Workflow, as it sits in the GitOps repository |
| `just argo` | Argo CD's app: in sync with `main`, and healthy |
| `just synced` | The same workflow in the cluster, then in Testkube |
| `just pr` | A pull request that breaks the checkout test |
| `just checks` | The Testkube check on that pull request, live |
| `just rerun` | Runs the tests again with an `@testkube` comment |
| `just fix` | Pushes the fix, so the check goes green |
| `just reset` | Closes the pull request and cleans up |

Related: [GitOps with Testkube](https://docs.testkube.io/articles/gitops-overview) · [Using Testkube with Argo CD](https://docs.testkube.io/articles/argocd-integration) · [the GitHub integration](https://docs.testkube.io/articles/git-integration)
