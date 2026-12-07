# testkube/after-sync/

Runs a smoke test each time Flux finishes deploying a new version of an app. Here the app is podinfo. The pattern is the same for any service Flux deploys.

| Path | What it is |
|---|---|
| `podinfo/` | What Flux applies: the podinfo app, the `podinfo-smoke` Test Workflow, its trigger, and read access for the trigger's listener |
| `bruno/` | The Bruno collection that `podinfo-smoke` runs: a health check and a version check |

## How a rollout starts its test

1. A commit on `main` changes `podinfo/deployment.yaml`, for example a new image tag.
2. Flux applies it within a minute and waits until podinfo is ready (`wait: true`).
3. Flux writes the commit into `status.lastAppliedRevision` of the `podinfo` Kustomization.
4. The runner's listener sees that field change. The trigger `podinfo-smoke-after-sync` runs `podinfo-smoke` with the revision as config.
5. The run checks out `bruno/` from this repository and runs it against podinfo in the cluster. The JUnit report is kept as an artifact.

Every new commit on `main` gives every Kustomization from this repository a new revision, so the test also runs after commits that do not touch podinfo. A separate GitRepository with `spec.ignore` does not change that, because the revision is the commit ID and every commit gets a new one. To run only when the app itself changes, trigger on the Deployment instead, with the event `deployment-image-update`. That event fires when Flux applies the new image, before the rollout is done, so it does not wait for the health check the way `lastAppliedRevision` does.

## What the runner needs

Both needs come from the same fact: the Kustomization lives in `flux-system`, not in `testkube`.

| Need | Why | Where it is set |
|---|---|---|
| Listen in `flux-system` | A runner's listener only watches its own namespace unless told otherwise | `listener.additionalNamespaces` in the runner's Helm values |
| Read Kustomizations | The runner's ServiceAccount has no access outside `testkube` | `podinfo/listener-access.yaml`: a Role and RoleBinding in `flux-system`, get, list and watch only |

## Values and where they come from

| Value | Where it comes from |
|---|---|
| `ghcr.io/stefanprodan/podinfo:6.17.0` | A release tag of [stefanprodan/podinfo](https://github.com/stefanprodan/podinfo) |
| Port `9898` | podinfo's default HTTP port. `/healthz` and `/readyz` are its probes, `/version` reports its version |
| `kustomize.toolkit.fluxcd.io`, `v1`, `Kustomization` | The group, version and kind of the Flux Kustomizations in this cluster (`kubectl -n flux-system get kustomizations`) |
| `.status.lastAppliedRevision` | The field Flux sets once a revision is applied and its health checks pass. In kustomize-controller it is written after `checkHealth` succeeds, so a failed rollout leaves it unchanged |
| `listener: testkube-runner` | The lab cluster's runner, which also watches `flux-system` |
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
