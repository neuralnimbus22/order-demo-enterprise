# rabbitmq

A small Go program that the two RabbitMQ templates run inside Testkube workflow steps.

| Mode | Template | What it does |
|---|---|---|
| `go run . publish` | `rabbitmq-notify` | Posts one JSON message per run: workflow, run name and ID, status, check counts, failed checks, time, link to the run. Waits for the broker to confirm it. |
| `go run . read` | `rabbitmq-read` | Reads every waiting message, prints each one, and checks four things: new messages arrived, the newest is recent, every message is well formed, every run passed. Writes `results.json` and `junit.xml`. |

## TLS and FIPS

- Both modes connect over TLS on 5671 and verify the broker's certificate with the CA in `RABBITMQ_CA`.
- The templates build with `GOFIPS140=v1.0.0`. That compiles in the Go Cryptographic Module v1.0.0, which holds CMVP certificate #5247, and turns FIPS 140-3 mode on. TLS then only uses approved versions, ciphers and curves.
- The program prints the FIPS mode, the TLS version and the cipher it got, and stops if FIPS mode is off. Set `FIPS_REQUIRED=false` to run it without FIPS mode.
- A validated module is one part of FIPS compliance, not all of it. See the [Go FIPS 140-3 page](https://go.dev/doc/security/fips140).

## Run the tests

```bash
cd tests/rabbitmq
go test ./...
GOFIPS140=v1.0.0 go build -o /tmp/rabbitmq . && go version -m /tmp/rabbitmq | grep FIPS
```

Environment variables are listed at the top of `main.go`. The password never appears in the output.
