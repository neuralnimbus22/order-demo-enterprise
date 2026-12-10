# testkube/

| Folder | Contents |
|---|---|
| [`pr-checks/`](pr-checks/) | The Test Workflows that run for every pull request: Playwright, k6 and a custom pytest journey, started together by `pr-suite`, and the trigger that starts `pr-suite` for each pull request |
| [`after-sync/`](after-sync/) | A small app, podinfo, that Flux deploys, with a Bruno smoke test that runs each time Flux finishes a rollout |
| [`property-based/`](property-based/) | Property-based tests: Hypothesis tests run on four pods, and Schemathesis tests of podinfo's API from its own schema |
| [`flux/`](flux/) | The Flux objects that apply `pr-checks/` and `after-sync/podinfo/` to the cluster and keep one ConfigMap per open pull request, plus `bootstrap.sh` to bring it all up |
| [`samples/`](samples/) | Commented reference TestWorkflows for this system |

Other workflows live outside the repo.
