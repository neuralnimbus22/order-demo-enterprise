# Stack checker

Uptime checks for the order-demo stack, driven by one config file.
Every check is a data entry in [`checks.json`](checks.json). [`check.py`](check.py) is the only logic.

```
tests/stack-checker/
  checks.json      the services and the checks: one entry per check
  check.py         runs each check, prints PASS/FAIL, writes results.json and junit.xml
  lab/rabbitmq.yaml   RabbitMQ for the lab, TLS only, which receives one message per run
```

## A check

```json
{ "name": "auth is up", "service": "auth", "path": "/health", "expect_status": 200 }
```

- `service` picks a base URL from the `services` block.
- `expect_status` is the HTTP status that counts as a pass.
- `expect_json` lists fields the JSON body must contain.
- `expect_non_empty_list` requires the body to be a non-empty JSON list.

A negative check expects an error. `unknown sku is rejected` passes only when the
catalog answers 404 with `"error": "unknown product"`.

To add a check, add an entry. No code changes.

## Run it

In Testkube, the workflow in [`testkube/stack-checker/`](../../testkube/stack-checker) runs it every
10 minutes inside the cluster, keeps the report, and posts the result to RabbitMQ.
`rabbitmq-progress-check` reads those messages back 5 minutes later and checks the stream is healthy.
`stack-checks-suite` runs both in one go, as child runs, on its own queue so it never takes the scheduled pair's messages.
The RabbitMQ steps are a Go program, [`tests/rabbitmq`](../rabbitmq), built in FIPS 140-3 mode.

Locally, with port-forwards, point the `services` URLs at `localhost` and run:

```bash
python3 check.py checks.json --out results
```

It exits 1 when any check fails. Standard library only.
