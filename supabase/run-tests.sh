#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
SUPABASE_BIN="${SUPABASE_BIN:-supabase}"
export SUPABASE_BIN
"$SUPABASE_BIN" start >/dev/null
"$SUPABASE_BIN" migration up --local
python3 supabase/tests/integration.py
