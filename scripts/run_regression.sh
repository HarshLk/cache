#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

read -r -a seeds <<< "${SEEDS:-1 17 20260802}"

focused_tops=(
    tb_backing_memory_model
    tb_cache_controller
    tb_comparator
    tb_data_array
    tb_replacement_unit
    tb_scoreboard
    tb_tag_array
    tb_writeback_buffer
)

for top in "${focused_tops[@]}"; do
    for seed in "${seeds[@]}"; do
        TOP="$top" \
        TEST="tb/tests/${top}.sv" \
        SEED="$seed" \
        WAVE="build/regression/${top}_seed${seed}.vcd" \
        ./scripts/run_sim.sh
    done
done

for ways in 1 2 4; do
    for seed in "${seeds[@]}"; do
        TOP=tb_smoke \
        TEST=tb/tests/tb_smoke.sv \
        SEED="$seed" \
        WAVE="build/regression/tb_smoke_ways${ways}_seed${seed}.vcd" \
        PARAMS="-Ptb_smoke.WAYS=${ways}" \
        ./scripts/run_sim.sh
    done
done

printf 'REGRESSION_PASS seeds=%s ways=1,2,4\n' "${seeds[*]}"
