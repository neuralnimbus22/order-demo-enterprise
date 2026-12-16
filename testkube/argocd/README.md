# testkube/argocd/

> **Testkube feature:** GitOps capability on the Testkube runner · [docs](https://docs.testkube.io/articles/gitops-overview) · in the dashboard under Environment Settings, Runners
>
> **What it does:** The runner watches its namespace for Testkube resources, such as Test Workflows, and copies them into the Testkube control plane.
>
> **The ask:** Keep Test Workflows in Git, apply them with Argo CD, and run them on every pull request. Argo CD applies `workflows/` into the runner's namespace. The runner copies each workflow into Testkube. The Testkube GitHub app runs the attached workflow on each pull request and posts the result back to it.
>
> **See it:** [the Argo CD app](application.yaml) · [the Test Workflow](workflows/checkout-journey.yaml) · [the test it runs](../../tests/checkout/)

| Path | What it is |
|---|---|
| `application.yaml` | The Argo CD app. It applies `workflows/` into the `testkube` namespace and keeps it in line with `main` |
| `workflows/checkout-journey.yaml` | The Test Workflow the GitHub app runs on each pull request: the pytest checkout journey in `tests/checkout/` |

## How a workflow gets from Git into Testkube

1. A merge to `main` changes a file in `workflows/`.
2. Argo CD sees the new commit and applies the folder into the `testkube` namespace. Argo CD checks Git every 3 minutes, or at once with `just argo-refresh`.
3. The Testkube runner in `testkube` has GitOps turned on. It copies each Test Workflow to the Testkube control plane.
4. The copy goes one way. A change made in the dashboard is overwritten the next time the runner syncs, so Git stays the source.

## How a pull request runs it

1. A pull request is opened, or gets a new commit.
2. The Testkube GitHub app runs the workflows attached to this repository in Testkube, here `checkout-journey`. It sets `revision` to the pull request's head, so the test code comes from the pull request.
3. The test runs on the runner in the cluster, against the services in `order-demo`.
4. The result comes back to the pull request as one check and one comment. When a test fails, the comment can include an AI summary of the failure.
5. A new comment with `@testkube` runs the tests again.

## Bring it up, once

1. `just argo-bootstrap` creates the Argo CD app. It needs `kubectl` access to the cluster.
2. In the Testkube dashboard, open Integrations, Git Integration. Connect this repository and attach `checkout-journey`. The Testkube GitHub app needs access to the repository.

## Values and where they come from

| Value | Where it comes from |
|---|---|
| Namespace `testkube` | Where the runner with GitOps turned on is installed, and the namespace it watches |
| `testkube-runner` | The runner's name in Testkube. `execution.target` pins every run to it |
| `revision` | Set by the GitHub app: `refs/pull/<number>/head` on a pull request. Without the app it stays `main` |
| `PR_NUMBER` | Set by the GitHub app. It becomes the `pr` tag on each run |
| The `argocd.argoproj.io` annotations on the job and pod | Testkube's [Argo CD guide](https://docs.testkube.io/articles/argocd-integration): they stop Argo CD from deleting the Job and Pod of a run that is still going |
| `targetRevision: main` | Argo CD follows `main`, so only merged changes reach the cluster |

## The demo, step by step

The `justfile` at the repository root runs the demo from a Mac. `just` lists the steps in order:

| Step | What it shows |
|---|---|
| `just workflow` | The Test Workflow as it sits in Git |
| `just argo` | Argo CD's app: in sync with `main` and healthy |
| `just synced` | The same workflow in the cluster and in Testkube |
| `just pr` | A pull request that breaks the checkout test |
| `just checks` | The Testkube check on that pull request, live |
| `just rerun` | Runs the tests again with an `@testkube` comment |
| `just fix` | Pushes the fix, so the check goes green |
| `just reset` | Closes the pull request and cleans up |

Related: [GitOps with Testkube](https://docs.testkube.io/articles/gitops-overview) · [Using Testkube with Argo CD](https://docs.testkube.io/articles/argocd-integration) · [the GitHub integration](https://docs.testkube.io/articles/git-integration)
