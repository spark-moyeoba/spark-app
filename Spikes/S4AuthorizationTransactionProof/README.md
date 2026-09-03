# P1 Gate 0 S4 — authorization and transaction capability proof

This directory is a disposable provider capability proof. Its schema, RPCs, users, and data are not P1 production migrations or endpoints and must not be deployed to the hosted project.

## Pinned tools

- Supabase CLI: `2.116.0`
- PostgreSQL: major version 17
- HTTP harness: macOS `curl` and `jq`

The harness creates three random local Auth users, exercises the Data API with their real `authenticated` JWTs and the local `anon` role, and removes the users and proof data on exit. It never prints or stores access tokens, API keys, generated passwords, or database credentials.

## Capability matrix

The proof covers:

- `authenticated` complete projection read inside the caller's group scope
- `anon` application-data read denial
- cross-group row non-disclosure
- non-exposed `private` schema route and direct base-table DML denial
- forged actor argument and out-of-scope mutation rejection without state change
- two concurrent authorized RPCs converging through a unique constraint, with the losing transaction's prior side effect rolled back
- fixed logical time used inside the same mutation transaction
- service-only test-clock control denied to `anon` and `authenticated`

## Run

From the repository root, provide the verified CLI path and run:

```sh
MOYEBA_SUPABASE_CLI=/absolute/path/to/supabase \
  Spikes/S4AuthorizationTransactionProof/run-local.sh
```

The command starts an isolated full local Supabase stack, resets it, runs pgTAP, executes the HTTP caller matrix, resets it again, and reruns pgTAP. It intentionally leaves the stack running for inspection. Remove only this spike's local stack with:

```sh
MOYEBA_SUPABASE_CLI=/absolute/path/to/supabase \
  Spikes/S4AuthorizationTransactionProof/stop-local.sh
```

S4 proves provider expression capability locally. It does not deploy the disposable proof to the hosted P1 project or replace later bundle-specific hosted race smoke.
