#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/regression
run_test() {
    local test_top="$1"
    local suffix="$2"
    shift 2
    local test_log="build/regression/${test_top}${suffix}.log"
    if ! ./sv_vcs -timescale=1ns/1ps -f rtl/files.f rtl/ring_node_stub.sv \
        "tb/${test_top}.sv" -top "$test_top" "$@" > "$test_log" 2>&1; then
        tail -60 "$test_log"
        return 1
    fi
    grep '^PASS:' "$test_log"
}
for test_top in tb_ring_node_stub tb_ring_packet_rx tb_ring_packet_tx tb_ring_node \
    tb_ring_node_ring tb_timer_bus_adapter tb_timer_bus_ring tb_timer_core \
    tb_ring_router tb_ring_system; do
    run_test "$test_top" ""
done
run_test tb_timer_bus_adapter _depth1 -pvalue+tb_timer_bus_adapter.DEPTH=1
run_test tb_timer_bus_adapter _depth16 -pvalue+tb_timer_bus_adapter.DEPTH=16
wrapper_log=build/regression/tb_dd_wrapper.log
if ! ./sv_vcs -timescale=1ns/1ps +incdir+. tb/tb_dd_wrapper.sv \
    -top tb_dd_wrapper > "$wrapper_log" 2>&1; then
    tail -60 "$wrapper_log"
    exit 1
fi
grep '^PASS:' "$wrapper_log"
