# testkube/after-sync/

> **Testkube feature:** Kubernetes Triggers · [docs](https://docs.testkube.io/articles/test-triggers) · in the dashboard under Integrations, Kubernetes Triggers
>
> **What it does:** It runs a Test Workflow when a Kubernetes resource changes in a way you define.
>
> **The ask:** Run tests once a Flux deployment finishes. With `wait: true`, Flux records a new revision on the Kustomization only after the deployment is healthy. The trigger runs the test when that revision changes.
>
> **See it:** [the trigger](podinfo/podinfo-smoke-trigger.yaml) · [the Test Workflow](podinfo/podinfo-smoke.yaml) · [the test it runs](bruno/)

Runs a smoke test each time Flux finishes deploying a new version of an app. Here the app is podinfo. The pattern is the same for any service Flux deploys.

| Path | What it is |
|---|---|
| `podinfo/` | What Flux applies: the podinfo app, the `podinfo-smoke` Test Workflow, its trigger, and read access for the trigger's listener |
| `bruno/` | The Bruno collection that `podinfo-smoke` runs: a health check and a version check |

## How a rollout starts its test

1. A commit on `main` changes `podinfo/deployment.yaml`, for example a new image tag.
2. Flux applies it within a minute and waits until podinfo is ready (`wait: true`).
3. Flux writes the commit into `status.lastAppliedRevision` of the `podinfo` Kustomization.
4. The runner's listener sees that field change on the Kustomization `podinfo` in `flux-system`. The trigger `podinfo-smoke-after-sync` runs `podinfo-smoke` with the revision as config.
5. The run checks out `bruno/` from this repository and runs it against podinfo in the cluster. The JUnit report is kept as an artifact.

Every new commit on `main` gives every Kustomization from this repository a new revision, so the test also runs after commits that do not touch podinfo. A separate GitRepository with `spec.ignore` does not change that, because the revision is the commit ID and every commit gets a new one. To run only when the app itself changes, trigger on the Deployment instead, with the event `deployment-image-update`. That event fires when Flux applies the new image, before the rollout is done, so it does not wait for the health check the way `lastAppliedRevision` does.

## What the runner and the trigger need

All four come from the same fact: the Kustomization lives in `flux-system`, not in `testkube`, where the runner and the trigger live.

| Need | Why | Where it is set |
|---|---|---|
| Listen in `flux-system` | A runner's listener only watches its own namespace unless told otherwise | `listener.additionalNamespaces` in the runner's Helm values |
| Read Kustomizations in `testkube` and `flux-system` | The listener watches the resource in every namespace it listens in, and the runner's ServiceAccount cannot read Kustomizations by default | `podinfo/listener-access.yaml`: a Role and RoleBinding in each namespace, get, list and watch only |
| Select the Kustomization by namespace | A trigger with no resource selector only matches resources in its own namespace | `selector.matchLabels` in the trigger: `testkube.io/resource-kind`, `testkube.io/resource-name` and `testkube.io/resource-namespace` |
| Pin the listener by id | The runner reads only `listener.match.id`. A trigger without an id goes to every listener in the environment | `listener.match.id` in the trigger |

## Values and where they come from

| Value | Where it comes from |
|---|---|
| `ghcr.io/stefanprodan/podinfo:6.17.0` | A release tag of [stefanprodan/podinfo](https://github.com/stefanprodan/podinfo) |
| Port `9898` | podinfo's default HTTP port. `/healthz` and `/readyz` are its probes, `/version` reports its version |
| `kustomize.toolkit.fluxcd.io`, `v1`, `Kustomization` | The group, version and kind of the Flux Kustomizations in this cluster (`kubectl -n flux-system get kustomizations`) |
| `.status.lastAppliedRevision` | The field Flux sets once a revision is applied and its health checks pass. In kustomize-controller it is written after `checkHealth` succeeds, so a failed rollout leaves it unchanged |
| `tkcagent_0eb548f60217796b` | The id of the runner `testkube-runner`, as the Testkube MCP's `list_agents` lists it |
| `testkube.io/resource-kind`, `-name`, `-namespace` | Labels the listener puts on every event it sees (`pkg/triggers/event.go` in [kubeshop/testkube](https://github.com/kubeshop/testkube)). The kind is compared without case |
| `agent-sa-testkube-runner` | `spec.template.spec.serviceAccountName` of `deploy/testkube-runner` in `testkube` |
| `@usebruno/cli@4.4.0` | The Bruno CLI release on npm that the test pins |
| `http://podinfo.podinfo.svc.cluster.local:9898` | The `podinfo` Service in namespace `podinfo` |

## Check

```bash
kubectl -n flux-system get kustomization podinfo
kubectl -n podinfo get deploy,svc
kubectl -n testkube get testworkflow podinfo-smoke
kubectl -n testkube get testtrigger podinfo-smoke-after-sync

# The revision Flux last applied. The trigger fires when this changes.
kubectl -n flux-system get kustomization podinfo -o jsonpath='{.status.lastAppliedRevision}{"\n"}'

# The namespaces the runner's listener watches. It must include flux-system.
kubectl -n testkube get deploy testkube-runner \
  -o jsonpath='{.spec.template.spec.containers[0].env[?(@.name=="TESTKUBE_WATCHER_NAMESPACES")].value}{"\n"}'
```
