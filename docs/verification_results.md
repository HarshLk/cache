# RTL Verification Results

## Scope

These are RTL simulation results. They do not claim FPGA implementation,
operating frequency, resource utilization, power, or hardware operation.

The recorded regression was run on 2026-08-02 from commit
`f5e1f1f1064d3ffac380de784fa3b8f74e8df401` with a clean tracked worktree.

## Tool Configuration

| Item | Value |
|---|---|
| RTL language | Verilog-2001 |
| Testbench language | Icarus-compatible SystemVerilog |
| Simulator | Icarus Verilog 12.0 stable |
| Waveform viewer | GTKWave 3.3.126 |
| Seeds | `1`, `17`, `20260802` |
| Production capacity | 16 KiB |
| Line size | 32 bytes |

## Regression Summary

The complete `make regression` run passed 48 of 48 cases:

| Group | Configurations per seed | Seeds | Cases | Result |
|---|---:|---:|---:|---:|
| Focused module tests | 8 | 3 | 24 | 24 passed |
| Fast four-set integration | 4 | 3 | 12 | 12 passed |
| Fixed 16 KiB integration | 4 | 3 | 12 | 12 passed |
| **Total** | | | **48** | **48 passed** |

The fixed 16 KiB configurations were:

| Ways | Sets | Tag parity | Directed behavior | Random traffic |
|---:|---:|---:|---|---|
| 1 | 512 | Enabled | Clean and dirty conflict eviction | Passed |
| 2 | 256 | Enabled | Clean and dirty conflict eviction | Passed |
| 4 | 128 | Enabled | Clean/dirty eviction, memory errors, parity faults | Passed |
| 4 | 128 | Disabled | Corrupt parity ignored without metadata changes | Passed |

Every integration run also checked processor-visible data with the independent
scoreboard, request/response backpressure, aligned line-memory requests, reset
abort, and dirty-invalid metadata invariants.

Parameter checks accepted four supported configurations and rejected six
invalid configurations covering ways, parity enable, line size, capacity,
set count, and address/tag width.

## Machine-Readable Evidence

`make regression` regenerates:

```text
reports/regression/summary.csv
reports/regression/summary.jsonl
reports/regression/logs/
build/regression/*.vcd
```

Each schema-v2 record contains the Git revision and dirty state, Icarus
version, test and geometry names, address width, capacity, line size, ways,
tag-parity setting, seed, result, log path, and VCD path. Generated reports are
ignored by Git; this document records the reviewed milestone result.

## Representative Waveforms

### Cold read miss and refill

The processor request is accepted, the aligned lower-memory read is issued and
acknowledged after deterministic stalls, refill data is accepted, eight words
are installed, and the processor response is asserted.

![Cold read miss and refill](images/cache_cold_miss.png)

### Clean tag-parity fault

The real integrated tag array is corrupted hierarchically by the testbench.
The comparator reports the affected way, the controller invalidates the clean
metadata, and the response reports `resp_tag_parity_err` without a fatal flag.
The same test separately verifies that a dirty corrupted tag is preserved and
returns both tag-parity and fatal flags.

![Integrated tag-parity fault](images/cache_tag_parity_faults.png)

The figures are rendered from
`tb_smoke_ways4_parity1_seed1_cache16k.vcd` using:

```bash
make render-waves
```

## Result Interpretation

The evidence supports describing this project as a modular, simulation-verified
write-back cache RTL design. FPGA timing, utilization, BRAM inference, power,
and board behavior remain future milestones and must not be inferred from these
simulation results.
