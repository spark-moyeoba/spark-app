# P1 Gate 0 S3 — local backend workflow proof

This directory is a disposable capability proof. Its schema and seed marker are not P1 production migrations or application endpoints.

## Pinned tools

- Supabase CLI: `2.116.0`
- macOS arm64 release SHA-256: `8b750455d7b02c989cec0c6c26599d28b0aefcbeedf20a315bb1d5215a185a83`
- Container runtime used for the recorded run: Colima `0.10.3`, Docker client `29.7.2`, Docker Engine `29.5.2`

Download the exact CLI from the official release and verify it against that release's `checksums.txt`. Do not commit the binary or credentials.

## Local proof

From the repository root, provide the verified CLI path and run:

```sh
MOYEBA_SUPABASE_CLI=/absolute/path/to/supabase \
  Spikes/S3LocalBackendWorkflow/run-local.sh
```

The script rejects any CLI version other than `2.116.0`, verifies that the local Data API schema list is exactly `api`, then runs:

1. local database start
2. migration + seed reset
3. pgTAP backend contract test
4. second reset
5. pgTAP backend contract test after reset

It intentionally leaves the isolated local stack running so its status can be inspected. Stop and remove only this spike's local state with:

```sh
MOYEBA_SUPABASE_CLI=/absolute/path/to/supabase \
  Spikes/S3LocalBackendWorkflow/stop-local.sh
```

Hosted schema parity is a separate S3 requirement. The recorded 2026-08-27 run verified the actual P1 project independently and records that evidence in `docs/P1_GATE_0_DRAFT.md`; this local proof does not derive or fake that hosted result.
