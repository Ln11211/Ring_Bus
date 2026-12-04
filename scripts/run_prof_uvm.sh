#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/prof_uvm

# sv_uvm can return success even after a UVM_FATAL, so inspect the report.
for bench in baby child teen; do
    log="build/prof_uvm/${bench}.log"
    if ! ./sv_uvm "${bench}.svp" > "$log" 2>&1; then
        tail -40 "$log"
        exit 1
    fi
    if ! grep -Eq '^UVM_ERROR[[:space:]]*:[[:space:]]*0$' "$log" ||
       ! grep -Eq '^UVM_FATAL[[:space:]]*:[[:space:]]*0$' "$log"; then
        tail -40 "$log"
        exit 1
    fi
    printf 'PASS: %s.svp (0 UVM errors, 0 fatals)\n' "$bench"
done
