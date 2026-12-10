# testkube/property-based/

> **Testkube feature:** Parallel steps · [docs](https://docs.testkube.io/articles/test-workflows-parallel) · set in the Test Workflow under `parallel`
>
> **What it does:** It runs one step as several pods at once and collects each pod's files.
>
> **The ask:** Run property-based tests at scale, next to the services they test, and see the smallest failing input when a rule breaks. `property-tests-parallel` runs Hypothesis tests on four pods, each with its own random inputs. `podinfo-api-properties` runs Schemathesis against podinfo's API inside the cluster. Both keep JUnit reports, so a failure shows in the execution's Reports tab with the input that caused it.
>
> **See it:** [the Hypothesis workflow](property-tests-parallel.yaml) · [the tests](hypothesis/) · [the Schemathesis workflow](podinfo-api-properties.yaml)

A property-based test states a rule that must hold for every input. The tool generates many inputs, checks the rule on each one, and shrinks any failure to the smallest input that still breaks the rule.

| Path | What it is |
|---|---|
| `hypothesis/` | A money `split()` function in two versions, one with a common rounding bug, and three Hypothesis property tests for it |
| `property-tests-parallel.yaml` | Runs the Hypothesis tests on four pods. Config `impl` picks the version: `fixed` (default) or `buggy` |
| `podinfo-api-properties.yaml` | Runs Schemathesis against podinfo's API inside the cluster, from podinfo's own Swagger schema. Config `checks` picks the checks: `all` (default), or a gate such as `not_a_server_error` |

## What a run shows

| Run | Result |
|---|---|
| `property-tests-parallel`, `impl=fixed` | Passes. Each of the four pods checks the three rules on 5,000 inputs each. The whole run takes about 19 seconds |
| `property-tests-parallel`, `impl=buggy` | Fails on purpose. On every pod the rule "shares add up to the total" breaks, and Hypothesis shrinks it to `total=1, n=2`: `split(1, 2)` returns `[0, 0]`. The Reports tab shows that input and a `@reproduce_failure` line that replays it |
| `podinfo-api-properties`, `checks=all` | Fails. From 36 generated test cases on 10 operations, Schemathesis reports 13 places where podinfo does not match its own schema, each with a `curl` line to reproduce. For example, `/healthz` returns `{"status":"OK"}` where the schema says a string |
| `podinfo-api-properties`, `checks=not_a_server_error` | Passes. The same kind of run as a gate: no server errors |

## Run it

From the dashboard, or with the Testkube CLI:

```bash
testkube run testworkflow property-tests-parallel --config impl=buggy -f
testkube run testworkflow podinfo-api-properties --config checks=not_a_server_error -f
```

## Values and where they come from

| Value | Where it comes from |
|---|---|
| `count: 4` | Four pods. Each draws its own random inputs, because the `nightly` profile sets `derandomize=False` |
| `nightly`, `max_examples=5000` | `hypothesis/conftest.py`. pytest loads it with `--hypothesis-profile=nightly`. Hypothesis's default is 100 inputs per test |
| `python:3.12-slim` | The Python image each pod runs. It is set on the parallel step itself, so the pods do not rely on a container setting at the workflow level |
| `hypothesis==6.170.40`, `pytest==9.2.0` | `hypothesis/requirements.txt`: the releases on PyPI on Dec 10, 2026 |
| `MONEY_IMPL` | Read by `hypothesis/money.py`. The workflow sets it from config `impl` |
| `fetch` to `/data/reports/pod-{{ index }}` | Copies each pod's JUnit file back, also from pods that failed. The last step keeps them as artifacts, and Testkube parses any JUnit XML among the artifacts |
| `ghcr.io/schemathesis/schemathesis:4.35.3` | The official Schemathesis image, pinned to the release of Dec 9, 2026. It runs as a non-root user and can write its report to `/data/reports` |
| `http://podinfo.podinfo.svc.cluster.local:9898/swagger.json` | The `podinfo` Service in namespace `podinfo`, from [`../after-sync/podinfo/`](../after-sync/podinfo/). podinfo serves its own Swagger schema at `/swagger.json` |
| `--include-path-regex` | Picks 10 of podinfo's 27 operations, the ones that are safe on a shared app. It leaves out `/panic`, `/readyz/disable`, `/fault_injection/enable`, `/delay`, `/chunked`, `/status/{code}`, `/cache`, `/store` and `/ws/echo` |
| `--max-examples=25`, `--request-timeout=5` | Up to 25 generated cases per operation in the fuzzing phase, and 5 seconds per request |
| `testkube-runner` | The runner inside the cluster with podinfo, as the Testkube MCP's `list_agents` lists it |

## Health scores

Each workflow here has a passing and a failing case on purpose. Workflow Health counts each switch between pass and fail as a flip, so its score drops. In real use, keep the merge gate and the long bug hunt in separate workflows. A failure in a random bug hunt is a bug found, not a flaky test.
