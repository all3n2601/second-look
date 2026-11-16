#!/usr/bin/env bash
# Copies the app's rules table into the edge function's shared folder so the
# identify function lists the same category ids the app knows.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p supabase/functions/_shared
cp assets/disposal_rules.json supabase/functions/_shared/disposal_rules.json
echo "synced assets/disposal_rules.json -> supabase/functions/_shared/disposal_rules.json"
