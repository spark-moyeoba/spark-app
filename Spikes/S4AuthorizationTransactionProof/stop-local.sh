#!/bin/sh

set -eu

spike_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
cli=${MOYEBA_SUPABASE_CLI:-supabase}

"$cli" stop --workdir "$spike_dir" --no-backup
