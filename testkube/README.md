# testkube/

| Folder | Contents |
|---|---|
| [`pr-checks/`](pr-checks/) | The Test Workflows that run for every pull request: Playwright, k6 and a custom pytest journey, started together by `pr-suite`, and the trigger that starts `pr-suite` for each pull request |
| [`after-sync/`](after-sync/) | A small app, podinfo, that Flux deploys, with a Bruno smoke test that runs each time Flux finishes a rollout |
| [`flux/`](flux/) | The Flux objects that apply `pr-checks/` and `after-sync/podinfo/` to the cluster and keep one ConfigMap per open pull request, plus `bootstrap.sh` to bring it all up |
| [`github-app/`](github-app/) | How the Testkube GitHub app runs `checkout-journey` on each pull request here. The workflow lives in the GitOps repository order-demo-gitops, and Argo CD keeps it in Testkube. The `justfile` at the repository root runs the demo |
| [`samples/`](samples/) | Commented reference TestWorkflows for this system |

Other workflows live outside the repo.
