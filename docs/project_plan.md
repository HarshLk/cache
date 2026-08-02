# Configurable Set-Associative Write-Back Cache

## 1. Project Goal

Design, verify, and implement a parameterized blocking cache with:

- Direct-mapped, 2-way, and 4-way configurations
- 32-bit aligned processor reads and writes
- 32-byte cache lines and a 256-bit lower-memory interface
- Write-back and write-allocate policies
- Invalid-way-first, tree pseudo-LRU replacement
- Even parity on valid tags
- Explicit tag-parity and lower-memory failure responses
- Reproducible simulation and Zynq-7000 implementation results

This is an undergraduate resume project. Its value comes from a complete
cache, strong verification, measured tradeoffs, and a hardware demonstration,
not from a large list of advanced architectural features.

## 2. Scope Decisions

### Included

- One outstanding processor transaction
- One outstanding lower-memory transaction
- Synchronous tag and data arrays
- Dirty victim writeback before refill
- Processor response backpressure
- Lower-memory request stalls and response backpressure
- Tag-parity checking and deterministic failure behavior
- Lower-memory read and write error handling
- Directed and seeded randomized verification
- Vivado utilization, timing, and power comparisons
- Deterministic programmable-logic self-test

### Deliberately excluded

- MSHRs and nonblocking misses
- Hit-under-miss or multiple outstanding requests
- Coherence
- Unaligned or partial-word requests
- Write-through and no-write-allocate modes
- Prefetching, victim caches, and background scrubbing
- Per-word data ECC
- AXI integration with the Zynq processing system

Removing data SECDED is an intentional scope decision. The stored data path is
fixed at 32 bits, and the final design has no unused codec modules, conditional
data widths, or dormant ECC response ports. Tag parity remains because it is a
small, integrated integrity feature with clear behavior and measurable cost.

## 3. Current Implementation Status

### Complete

- [x] Repository, Make workflow, and interface contract
- [x] Parity-aware tag comparator
- [x] Synchronous tag array
- [x] Synchronous 32-bit data array
- [x] 1/2/4-way pseudo-LRU replacement unit
- [x] Writeback buffer
- [x] Variable-latency lower-memory model
- [x] Processor-visible reference scoreboard
- [x] Blocking cache controller
- [x] Full non-ECC structural datapath integration
- [x] SECDED interface and dead-code removal

### Remaining

- [x] Dedicated integration fault-injection coverage for tag parity
- [x] Randomized full-cache regression across configurations and seeds
- [x] Machine-readable CSV/JSONL regression summaries
- [x] 4-way parity-disabled integration comparison
- [x] Reproducible waveform figures and documented audit
- [ ] Zynq-7000 wrapper and hardware self-test
- [ ] Board constraints and reproducible Vivado batch flow
- [ ] Post-route utilization, timing, and power measurements
- [ ] Final results document and resume bullets populated with measurements

## 4. Tools

### Portable verification

- Verilog-2001 synthesizable RTL
- Icarus Verilog and `vvp`
- Icarus-compatible SystemVerilog testbenches
- GTKWave and VCD waveform review
- `svlint` and compiler warnings
- Make and shell scripts

### FPGA implementation

- AMD Vivado synthesis and implementation
- Vivado timing and utilization reports
- Vivado power estimation using representative switching activity
- Optional Integrated Logic Analyzer for hardware debug

The initial target part is `xc7z020clg400-1`, commonly used by Zynq-7000
development boards. The actual board part and pin constraints must be confirmed
before the constraints file is finalized.

## 5. Design Configuration

| Property | Default |
|---|---:|
| Address width | 32 bits |
| Cache capacity | 16 KiB |
| Line size | 32 bytes |
| Words per line | 8 |
| Associativity | 4 ways |
| Processor word | 32 bits |
| Stored word | 32 bits |
| Lower-memory line | 256 bits |
| Tag protection | Even parity |

For the default 4-way design:

```text
sets             = 16384 / (32 * 4) = 128
byte offset bits = log2(32) = 5
set index bits   = log2(128) = 7
tag bits         = 32 - 7 - 5 = 20
```

Associativity changes the set count and tag width while total data capacity
and line size stay constant.

The exact port lists, reset rules, flattened bus ordering, replacement-state
convention, and timing examples are frozen in `docs/architecture.md`.

## 6. Processor and Memory Behavior

### Processor protocol

- A request transfers on `req_valid && req_ready`.
- The cache deasserts `req_ready` until the response completes.
- A response transfers on `resp_valid && resp_ready`.
- Response data and error fields remain stable during backpressure.
- Reads and writes both receive a response.
- Requests with `req_addr[1:0] != 0` are outside the architectural contract.

### Lower-memory protocol

- Requests transfer one 32-byte aligned line.
- A read response returns 256 data bits plus an error flag.
- A write response acknowledges success or failure.
- Request fields remain stable while stalled.
- The cache issues at most one outstanding transaction.
- A failed writeback must not be treated as committed.

### Read hit

The controller looks up all tags for the set, checks validity and parity,
selects the matching way, synchronously reads the requested 32-bit word,
updates replacement state, and returns the word.

### Write hit

The controller writes the selected 32-bit word, preserves the other words,
sets dirty metadata, updates replacement state, and returns completion.

### Clean miss

The controller chooses the lowest invalid way or the pseudo-LRU victim, reads
the requested line from lower memory, installs eight words and clean metadata,
then replays the original operation.

### Dirty miss

The controller reads the victim's eight words into the writeback buffer,
writes the complete victim line to lower memory, waits for acknowledgement,
then performs the refill and replay. Victim data is not overwritten before a
successful write acknowledgement.

## 7. Integrity and Error Policy

### Tag parity

Each tag stores one even-parity bit. Only valid ways are checked, and a
parity-bad way cannot hit. A corrupted clean way is invalidated and reported
with `resp_tag_parity_err`. A corrupted dirty way is preserved and reported
with both `resp_tag_parity_err` and `resp_fatal_err`, because its untrusted tag
cannot safely form a writeback address.

The parity-disabled configuration is retained only for controlled PPA
comparison. In that configuration, parity outputs stay zero and parity cannot
suppress a tag hit.

### Fatal failures

`resp_fatal_err` reports conditions for which the request cannot complete with
usable data:

- Lower-memory refill error
- Lower-memory writeback error
- Multiple matching valid tags, which violates the cache invariant

Failed lower-memory writes do not update the backing-memory model. Failed
refills do not install a valid line. Errors are response properties and remain
stable until the processor accepts the response.

## 8. RTL Organization

```text
rtl/cache/
  cache_top.v             Structural integration
  cache_controller.v      Blocking FSM and transaction state
  comparator.v            Tag match and parity checking
  tag_array.v             Tags, valid, dirty, and parity metadata
  data_array.v            Synchronous 32-bit word storage
  replacement_unit.v      Invalid-first and pseudo-LRU selection
  writeback_buffer.v      Eight-word dirty-line assembly
```

No board-specific primitive belongs in this tree. FPGA wrappers and self-test
logic belong under `fpga/rtl/` so simulation of the core stays portable.

## 9. Verification Architecture

### Reusable components

`tb/models/backing_memory_model.sv` models one outstanding line transaction,
deterministic seeded stalls and latency, response backpressure, persistent
writes, controlled errors, reset abort, alignment checking, and preload/inspect
tasks.

`tb/common/scoreboard.sv` checks processor-visible results against an
independent word-addressed reference memory. It intentionally does not model
cache ways, replacement state, or internal controller states.

### Unit tests

Each RTL module has a focused test for its interface, corner cases, seeded
random behavior, timeout, optional VCD, and explicit `TEST_PASS` result.

### Integration tests

The integrated cache must cover:

- Cold read miss and subsequent read hit
- Write miss allocation and subsequent readback
- Write hit with dirty metadata
- Clean and dirty eviction
- Multiple words within one line
- Conflicting addresses mapping to one set
- Processor response backpressure
- Lower-memory request stalls and response latency
- Failed refill and failed writeback
- Tag-parity failure on valid metadata
- Reset with cached contents and reset during a lower-memory transaction
- Seeded randomized reads/writes checked by the scoreboard

### Required configurations

Every release regression runs:

| Configuration | Ways | Tag parity | Purpose |
|---|---:|---:|---|
| A | 1 | On | Direct-mapped behavior |
| B | 2 | On | Two-way replacement behavior |
| C | 4 | On | Default full design |
| D | 4 | Off | Incremental tag-parity PPA cost |

Functional release acceptance requires ways 1, 2, and 4 with tag parity on.
Each randomized test records its seed, and failures must be replayable with the
same command.

### Waveform audit

Passing console output is necessary but not sufficient for a milestone. Review
representative VCDs for:

- Stable valid/ready payloads under backpressure
- One-cycle synchronous array behavior
- Aligned lower-memory addresses
- Complete eight-word writeback and install sequences
- No overlapping memory transactions
- Correct response flag duration
- No `x` or `z` on architectural outputs after reset

## 10. Zynq-7000 Implementation Plan

### 10.1 Programmable-logic boundary

Instantiate `cache_top` in a board wrapper with:

- A board clock passed through the appropriate clocking resource
- A synchronized reset source
- A small synthesizable lower-memory RAM model
- A deterministic self-test traffic generator
- Pass/fail and progress outputs mapped to LEDs, UART, or ILA probes

The first hardware version stays entirely in programmable logic. It does not
require the ARM processing system or an AXI bridge, keeping the demonstration
aligned with the verified core protocol.

### 10.2 Hardware self-test sequence

1. Reset the cache while retaining initialized backing RAM.
2. Read known words and confirm cold misses return expected data.
3. Repeat reads and observe reduced lower-memory request count.
4. Write and read back multiple offsets in one cache line.
5. Force set conflicts to exercise clean replacement.
6. Dirty a line, force eviction, and verify backing RAM receives the line.
7. Repeat enough deterministic traffic to exercise every set and way.
8. Latch pass/fail and a diagnostic code for board observation.

Tag-parity fault injection may be added to the FPGA wrapper only if it can be
implemented without changing the core interface. It is optional for the board
demo because the simulation suite is the primary fault-verification evidence.

### 10.3 Vivado flow

Create batch Tcl scripts that:

1. Create an out-of-tree project or in-memory project.
2. Add the core RTL, wrapper, self-test, and selected board constraints.
3. Set the exact Zynq-7000 part and top module.
4. Run synthesis and implementation.
5. Emit utilization, timing summary, clock, and power reports.
6. Write the bitstream when timing passes.
7. Copy only summarized, reviewable results into version-controlled docs.

The exact Vivado version, target part, clock constraint, synthesis strategy,
implementation strategy, and random seeds must be recorded for reproducibility.

## 11. PPA Measurement Plan

Compare the four configurations in Section 9 using identical source revision,
tool version, target part, constraints, and strategies. Record:

- LUTs and LUTRAM
- Flip-flops
- BRAM tiles
- Clock buffers and other significant primitives
- Worst negative slack and achieved clock period
- Total on-chip power estimate and assumptions
- Tag-parity comparator/resource contribution
- Associativity cost and likely critical-path logic

FPGA BRAM allocation is discrete, so report both logical storage bits and
actual BRAM tiles. Do not claim ASIC area, timing, or power from FPGA reports.

## 12. Development Stages

### Stage 1: Core modules - complete

Focused unit tests established array timing, flattened ordering, replacement
policy, comparison/parity behavior, and writeback assembly.

### Stage 2: Verification infrastructure - complete

The variable-latency memory model and restrained processor-visible scoreboard
provide independent integration checking.

### Stage 3: Blocking integration - complete

The controller and structural top implement hits, clean misses, dirty misses,
refill, writeback, response backpressure, tag-parity policy, and fatal
lower-memory errors.

### Stage 4: Regression hardening - complete

- [x] Add explicit tag-parity corruption at integration level.
- [x] Expand randomized traffic and multi-seed automation.
- [x] Run 1/2/4-way parity-enabled regressions.
- [x] Run a 4-way parity-disabled comparison.
- [x] Generate concise CSV and JSONL regression summaries.
- [x] Archive waveform-audit evidence.

### Stage 5: FPGA demonstration

- Add the board wrapper, self-test, and synthesizable backing RAM.
- Add timing and pin constraints for the actual board.
- Run batch synthesis and implementation.
- Program the FPGA and document hardware results.

### Stage 6: Final presentation

- [x] Summarize architecture and simulation verification results.
- [x] Add architecture/FSM diagrams and selected waveforms.
- Replace placeholder resume claims with measured numbers.
- Tag a reproducible release commit.

## 13. Deliverables

- Synthesizable modular Verilog RTL
- Self-checking unit and integration testbenches
- Seeded regression commands and summaries
- Representative audited VCD waveforms
- Frozen interface and behavior documentation
- Reproducible Vivado Tcl flow
- Zynq-7000 constraints, wrapper, self-test, and bitstream
- Post-route utilization, timing, and power report summary
- Final project summary and evidence-based resume bullets

## 14. Resume and Interview Topics

Use measured values only after the FPGA flow is complete. Appropriate final
topics include:

- Blocking valid/ready protocol and response backpressure
- Write-back/write-allocate miss sequencing
- Invalid-first tree pseudo-LRU behavior across associativities
- Synchronous RAM latency and Vivado BRAM inference
- Why corrupted tag metadata must not form a dirty writeback address
- Difference between lower-memory request acceptance and completion
- Independent scoreboard design and seeded randomized verification
- LUT, BRAM, timing, and power tradeoffs across 1/2/4-way designs
- Why data ECC was removed to keep the final project coherent and complete

A defensible resume statement should follow this form after measurement:

> Designed and verified a parameterized 32-bit write-back cache supporting
> direct-mapped, 2-way, and 4-way organizations, with tag-parity protection,
> seeded randomized checking, and Zynq-7000 implementation at X MHz using Y
> LUTs and Z BRAM tiles.
