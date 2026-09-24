#!/bin/sh

set -eu

expected_cli_version="2.116.0"
spike_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
cli=${MOYEBA_SUPABASE_CLI:-supabase}

actual_cli_version=$("$cli" --version | sed -n '1p')
if [ "$actual_cli_version" != "$expected_cli_version" ]; then
  echo "Expected Supabase CLI $expected_cli_version, got $actual_cli_version" >&2
  exit 1
fi

if ! grep -Fqx 'schemas = ["api"]' "$spike_dir/supabase/config.toml"; then
  echo 'Local Data API schemas must be exactly ["api"].' >&2
  exit 1
fi

if ! grep -Fqx 'auto_expose_new_tables = false' "$spike_dir/supabase/config.toml"; then
  echo 'Local Data API automatic exposure must be disabled.' >&2
  exit 1
fi

"$cli" start --workdir "$spike_dir" >/dev/null
"$cli" db reset --workdir "$spike_dir" --local --yes
"$cli" test db --workdir "$spike_dir"
MOYEBA_SUPABASE_CLI="$cli" "$spike_dir/run-http-caller-matrix.sh"
"$cli" db reset --workdir "$spike_dir" --local --yes
"$cli" test db --workdir "$spike_dir"
