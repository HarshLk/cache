# Set-Associative Cache Controller with SECDED ECC

A modular Verilog implementation of a blocking, parameterized cache controller
with write-back allocation, pseudo-LRU replacement, per-word SECDED ECC, and
tag parity. The project begins with portable simulation using Icarus Verilog
and GTKWave, then moves to implementation on a Zynq-7000 FPGA using AMD Vivado.

The design is intentionally scoped as an undergraduate RTL project. It favors
complete behavior, strong verification, reproducible results, and clear design
tradeoffs over additional architectural features.

## Status

Repository scaffolding and the detailed specification are complete. RTL and
testbench implementation have not started.

## Core Configuration

| Property | Default |
|---|---:|
| Data capacity | 16 KiB |
| Cache line | 32 bytes |
| Associativity | 4 ways |
| Processor data width | 32 bits |
| Write policy | Write-back, write-allocate |
| Replacement | Tree pseudo-LRU |
| Data protection | SECDED Hamming `(39,32)` |
| Tag protection | Even parity |
| Outstanding requests | 1 |

Supported associativities are direct-mapped, 2-way, and 4-way. The processor
interface accepts aligned 32-bit reads and writes.

## Scope

The project includes:

- A blocking cache controller with explicit valid/ready interfaces
- Invalid-way-first victim selection and pseudo-LRU replacement
- Dirty-line writeback before refill
- Single-bit correction and double-bit detection
- Safe clean/dirty policies for data and tag failures
- Deterministic and randomized self-checking tests
- Fault injection and portable coverage counters
- Reproducible FPGA resource, timing, and power comparisons
- A deterministic hardware self-test on a Zynq-7000 device

It deliberately excludes MSHRs, hit-under-miss behavior, coherence, unaligned
accesses, partial writes, AXI cache integration, and background scrubbing.

## Tool Flow

### Current: RTL verification

- Verilog-2001 for synthesizable RTL
- Icarus Verilog with `-g2012` for compilation
- `vvp` for simulation
- GTKWave for VCD inspection
- Make and shell scripts for reproducible regressions

The testbench uses an Icarus-compatible SystemVerilog subset. Portable
procedural checks and explicit coverage counters are used instead of depending
on unsupported UVM, covergroups, or full concurrent SVA.

### Later: FPGA implementation

- AMD Vivado synthesis and implementation
- Post-route utilization and timing reports
- Activity-informed FPGA power estimation
- Zynq-7000 programmable-logic demonstration
- Optional Vivado ILA visibility

The default target is `xc7z020clg400-1`. Board-specific constraints will be
added when the exact development board is selected.

## Repository Layout

```text
.
|-- rtl/
|   |-- cache/          Cache controller, arrays, replacement, and integration
|   `-- ecc/            SECDED encoder and decoder
|-- tb/
|   |-- common/         Driver, scoreboard, checkers, and coverage tracking
|   |-- models/         Backing-memory and other reusable models
|   `-- tests/          Separate directed and randomized test tops
|-- fpga/
|   |-- rtl/            Zynq demonstration wrapper and self-test logic
|   |-- constraints/    Board and timing constraints
|   `-- tcl/            Vivado batch implementation scripts
|-- scripts/            Portable local workflow helpers
|-- docs/               Architecture, verification, and results documents
|-- build/              Ignored simulator outputs and waveforms
`-- reports/            Ignored generated regression and FPGA reports
```

## Modularity Rules

- Keep one synthesizable module per Verilog file.
- Keep `cache_top.v` as structural integration rather than a monolithic module.
- Separate the controller, arrays, tag comparison, replacement policy,
  writeback storage, encoder, and decoder.
- Keep reusable testbench infrastructure independent from individual tests.
- Keep board-specific logic outside the core `rtl/` tree.
- Select supported cache configurations through parameters, not copied source
  variants.
- Keep generated files out of source directories.

## Local Workflow

Check the required local tools:

```bash
make tools
```

After a test has been implemented, compile and run it with:

```bash
make sim TEST=tb/tests/tb_smoke.sv TOP=tb_smoke
```

Open its waveform with:

```bash
make wave WAVE=build/tb_smoke.vcd
```

Remove generated outputs:

```bash
make clean
```

Randomized tests must print their seed so failures can be replayed.

## Planned Development

1. Implement and unit-test the SECDED encoder and decoder.
2. Implement cache metadata, data storage, comparison, and pseudo-LRU modules.
3. Integrate the blocking controller and line-memory interface.
4. Complete directed, randomized, writeback, and fault-injection regressions.
5. Run the four-configuration Vivado comparison.
6. Implement the deterministic Zynq-7000 hardware demonstration.
7. Publish measured results and final resume bullets.

## Documentation

The complete architecture, interfaces, error policies, verification plan,
Vivado methodology, and Zynq implementation plan are in
[docs/project_plan.md](docs/project_plan.md).

## Version-Control Practice

Changes are committed in small, reviewable units. RTL modules, their tests,
build tooling, documentation changes, and generated-result summaries should be
committed separately whenever they represent independent behavior.

