# Configurable Set-Associative Cache Controller with SECDED ECC

**An undergraduate RTL, verification, and FPGA implementation project targeting
the AMD Zynq-7000 family**

---

## 1. Project Objective

Design and verify a parameterized set-associative cache controller with:

- Write-back, write-allocate operation
- Direct-mapped, 2-way, and 4-way configurations
- Tree-based pseudo-LRU replacement
- SECDED Hamming ECC on every 32-bit data word
- Parity detection on cache tags
- Correct dirty-line writeback behavior
- A self-checking Icarus Verilog testbench with procedural checks, coverage
  counters, fault injection, and GTKWave traces
- A later reproducible AMD Vivado flow for synthesis, implementation, timing
  analysis, resource utilization, and power estimation
- A hardware demonstration in the programmable logic of a Zynq-7000 FPGA

The project is intentionally a **blocking cache**. It accepts one processor
request at a time and completes that request before accepting another. A
non-blocking miss path and MSHR are deliberately excluded because they add
request-ordering, hazard, and verification complexity without being necessary
for a strong undergraduate project.

The project should prioritize correctness, clear interfaces, reproducible
results, and the ability to explain every design decision. Additional
architectural features should not be added until the complete design,
verification suite, FPGA implementation, and documentation are finished.

---

## 2. Scope and Non-Goals

### 2.1 Included

- One blocking processor request at a time
- 32-bit aligned reads and writes
- Fixed 32-byte cache lines
- Write-back and write-allocate
- Invalid-way-first victim selection
- Tree pseudo-LRU for 2-way and 4-way operation
- Dirty victim writeback before refill
- Per-word SECDED encode, decode, correction, and reporting
- Tag parity generation, checking, and safe error handling
- Simulation-only and FPGA-demonstration fault injection
- FPGA resource, post-route timing, and estimated power comparisons

### 2.2 Explicitly excluded

- Multiple outstanding requests
- MSHRs and hit-under-miss behavior
- Write-through mode
- Byte and halfword stores
- Arbitrary non-power-of-two associativity
- Coherence
- Virtual addressing
- Background scrubbing
- Split instruction and data caches
- Power gating
- RISC-V core integration
- AXI cache-coherent integration with the Zynq processing system

The Zynq-7000 implementation is a programmable-logic demonstration of the
cache controller. It is not intended to replace or modify the ARM processor's
internal caches.

---

## 3. Languages and Tools

### 3.1 RTL language

Use **Verilog-2001 wherever practical** for synthesizable design files:

```text
rtl/cache/*.v
rtl/ecc/*.v
fpga/rtl/*.v
```

Use SystemVerilog only where it provides verification features that plain
Verilog does not provide cleanly:

```text
tb/common/*.sv
tb/models/*.sv
tb/tests/*.sv
```

Compile the testbench with Icarus Verilog's `-g2012` mode, but keep it within
the subset Icarus supports reliably. Use `$urandom`, tasks, functions,
procedural checks, `$fatal`, and explicit coverage counters. Do not depend on
covergroups, UVM, classes, or full concurrent SVA in the initial workflow.
Vivado-specific assertions or coverage may be added later in separate files
without changing the production RTL.

### 3.2 Tool flow

| Stage | Purpose | Tool |
|---|---|---|
| Current | RTL entry | Verilog-2001 |
| Current | Testbench | Icarus-compatible SystemVerilog subset |
| Current | Compile and simulate | Icarus Verilog (`iverilog` and `vvp`) |
| Current | Waveform debug | GTKWave |
| Current | Regression automation | Make and shell scripts |
| Current | Version control | Git |
| Optional current | Fast lint | Verilator |
| Later FPGA | RTL synthesis | Vivado Synthesis |
| Later FPGA | Placement and routing | Vivado Implementation |
| Later FPGA | Static timing | Vivado `report_timing_summary` |
| Later FPGA | Resource reporting | Vivado `report_utilization` |
| Later FPGA | Power estimation | Vivado `report_power` |
| Later FPGA | On-chip debug | Vivado ILA |

The immediate development loop is:

```text
edit Verilog RTL
  -> compile with iverilog -g2012
  -> run with vvp
  -> inspect generated VCD in GTKWave when required
  -> replay failing random seed
```

The FPGA flow begins only after the Icarus regression passes in every supported
cache configuration.

### 3.3 Modularity rules

- Put one synthesizable module in each Verilog source file.
- Keep cache-control modules under `rtl/cache/` and ECC modules under
  `rtl/ecc/`.
- Keep `cache_top.v` structural: it should connect modules rather than contain
  the complete controller implementation.
- Keep replacement, comparison, arrays, ECC, and writeback storage in separate
  modules with narrow, documented interfaces.
- Keep reusable drivers and checkers under `tb/common/`, memory models under
  `tb/models/`, and each test scenario under `tb/tests/`.
- Keep FPGA wrappers, clocks, ILA wiring, and self-test logic outside the core
  cache RTL under `fpga/`.
- Do not place board-specific primitives or Vivado IP inside `rtl/`.
- Avoid duplicate implementations selected by copy-pasting files. Use Verilog
  parameters and generate blocks for supported configurations.
- Keep generated waves, simulator executables, reports, and Vivado products out
  of source directories.

### 3.4 FPGA result terminology

| Purpose | Reported result |
|---|---|
| Resource use | LUTs, flip-flops, and block RAMs |
| Timing | Post-route delay, slack, and estimated Fmax |
| Power | Estimated FPGA on-chip power with stated activity assumptions |

This is an FPGA implementation study. Results must be reported as LUTs,
flip-flops, block RAMs, post-route timing, and estimated FPGA power. Do not
describe FPGA resource utilization as ASIC standard-cell area.

---

## 4. Default Cache Configuration

| Parameter | Default value |
|---|---:|
| Address width | 32 bits |
| Cache data capacity | 16 KiB |
| Cache line size | 32 bytes |
| Associativity | 4 ways |
| Number of sets | 128 |
| Words per line | 8 |
| Processor word size | 32 bits |
| Write policy | Write-back, write-allocate |
| Replacement policy | Tree pseudo-LRU |
| Data protection | SECDED Hamming `(39,32)` |
| Tag protection | Even parity |
| Maximum outstanding processor requests | 1 |

### 4.1 Address breakdown

For the default configuration:

```text
sets       = 16384 / (32 * 4) = 128
index bits = log2(128)         = 7
offset bits = log2(32)         = 5
tag bits   = 32 - 7 - 5        = 20
```

| Field | Width | Address bits |
|---|---:|---|
| Tag | 20 | `[31:12]` |
| Set index | 7 | `[11:5]` |
| Word index | 3 | `[4:2]` |
| Byte offset | 2 | `[1:0]` |

Only 32-bit aligned requests are legal, so `req_addr[1:0]` must be `2'b00`.

### 4.2 Legal parameter combinations

The implementation must check or document these requirements:

- `WAYS` is 1, 2, or 4.
- `CACHE_BYTES` is a power of two.
- `LINE_BYTES` is a power of two.
- `LINE_BYTES` is divisible by 4.
- The computed number of sets is a power of two.
- Cache capacity remains identical when comparing associativity.
- Direct-mapped mode does not instantiate unused pseudo-LRU state.

Recommended Verilog parameters:

```verilog
parameter ADDR_WIDTH  = 32;
parameter CACHE_BYTES = 16384;
parameter LINE_BYTES  = 32;
parameter WAYS        = 4;
parameter ECC_ENABLE  = 1;
parameter TAG_PARITY_ENABLE = 1;
```

---

## 5. External Interface Contract

The interfaces are intentionally small and independent of AXI. This keeps the
cache controller understandable and allows the same RTL to be used in
simulation and in the Zynq programmable-logic demonstration.

### 5.1 Clock and reset

| Signal | Direction | Description |
|---|---|---|
| `clk` | input | Rising-edge clock |
| `reset_n` | input | Active-low synchronous reset |

Only valid/dirty metadata, controller state, response state, and other required
control state should be reset. Data and tag RAM contents do not need reset
because invalid entries are ignored.

### 5.2 Processor request interface

| Signal | Direction | Width | Description |
|---|---|---:|---|
| `req_valid` | input | 1 | Processor request is valid |
| `req_ready` | output | 1 | Cache can accept the request |
| `req_write` | input | 1 | `1` for write, `0` for read |
| `req_addr` | input | 32 | Aligned byte address |
| `req_wdata` | input | 32 | Write data |

A request is accepted only on a rising edge where both `req_valid` and
`req_ready` are high. The cache latches the complete request. `req_ready` is
low while that request is being processed.

### 5.3 Processor response interface

| Signal | Direction | Width | Description |
|---|---|---:|---|
| `resp_valid` | output | 1 | Response is available |
| `resp_ready` | input | 1 | Processor accepts the response |
| `resp_rdata` | output | 32 | Read data; undefined for writes or errors |
| `resp_correctable_err` | output | 1 | A one-bit ECC error was corrected |
| `resp_uncorrectable_err` | output | 1 | A double-bit ECC error was detected |
| `resp_tag_parity_err` | output | 1 | A tag parity error was observed |
| `resp_fatal_err` | output | 1 | The operation cannot be recovered safely |

All response fields must remain stable while `resp_valid` is high and
`resp_ready` is low. A write also produces a response so that the requester
knows when the operation has completed.

Data is usable when `resp_correctable_err` is the only asserted error flag.
The requester must not consume `resp_rdata` when `resp_uncorrectable_err`,
`resp_tag_parity_err`, or `resp_fatal_err` is asserted. The cache still
completes the handshake; it must not hang indefinitely after reporting an
error.

### 5.4 Lower-memory line interface

The backing-memory interface transfers one complete 32-byte line per
transaction. A line-wide interface keeps the cache controller independent of
AXI burst details.

| Signal | Direction | Width | Description |
|---|---|---:|---|
| `mem_req_valid` | output | 1 | Memory request is valid |
| `mem_req_ready` | input | 1 | Memory accepts the request |
| `mem_req_write` | output | 1 | `1` for line writeback, `0` for refill |
| `mem_req_addr` | output | 32 | 32-byte-aligned line address |
| `mem_req_wdata` | output | 256 | Dirty line writeback data |
| `mem_resp_valid` | input | 1 | Read data or write acknowledgement valid |
| `mem_resp_ready` | output | 1 | Cache accepts the memory response |
| `mem_resp_rdata` | input | 256 | Refill data for a memory read |
| `mem_resp_error` | input | 1 | Backing-memory transaction failed |

Only one lower-memory transaction may be outstanding. A writeback must receive
an acknowledgement before the refill request is issued. Requests and responses
must remain stable under backpressure.

---

## 6. Cache Operation

### 6.1 Lookup

For an accepted processor request:

1. Read all tags and metadata for the indexed set.
2. Check parity on every valid tag read from that set.
3. Compare parity-clean valid tags with the request tag.
4. Require zero or one matching way; multiple matches are an error.
5. On a hit, perform the requested read or write.
6. On a miss, select an invalid way first; otherwise use pseudo-LRU.

### 6.2 Read hit

1. Read the selected 39-bit protected word.
2. Decode SECDED.
3. Return unchanged data if no error exists.
4. Correct and return data for a single-bit error.
5. Rewrite the corrected codeword into the array before completing the request.
6. Report but do not return usable data for an uncorrectable error.
7. Update pseudo-LRU state after a successful access.

The single-bit rewrite is correction-on-access, not a background scrubber.

### 6.3 Write hit

Because only complete 32-bit writes are supported:

1. Encode the new 32-bit word into a 39-bit SECDED codeword.
2. Replace the selected word.
3. Set the line dirty.
4. Update pseudo-LRU state.
5. Return a successful write response.

No read-modify-write operation is required for a full aligned word store.

### 6.4 Miss and replacement

The miss sequence is:

```text
capture request
  -> choose invalid way or pseudo-LRU victim
  -> check dirty victim data for ECC errors
  -> write back dirty victim, if required
  -> request refill
  -> encode and install the complete refill line
  -> replay the original request
  -> return response
```

The refill must never overwrite a dirty victim before the writeback has been
acknowledged.

### 6.5 Pseudo-LRU

- Direct-mapped mode uses no replacement state.
- Two-way mode uses one bit per set.
- Four-way mode uses three tree bits per set.
- Invalid ways always have priority over pseudo-LRU selection.
- A successful hit or completed refill updates the tree so that the accessed
  way becomes most recently used according to the chosen bit convention.
- The RTL and documentation must use one explicit, consistent meaning for each
  tree bit.

---

## 7. ECC and Error Handling

### 7.1 SECDED code

Each 32-bit word is encoded as:

```text
32 data bits + 6 Hamming parity bits + 1 overall parity bit = 39 bits
```

The encoder and decoder must document codeword bit placement and use the same
even-parity convention.

### 7.2 Decoder behavior

| Syndrome | Overall parity mismatch | Meaning | Action |
|---|---:|---|---|
| 0 | 0 | No error | Return data |
| Nonzero | 1 | Single-bit codeword error | Correct, return, and rewrite |
| 0 | 1 | Overall parity-bit error | Return data and rewrite parity |
| Nonzero | 0 | Detected double-bit error | Do not return usable data |

SECDED guarantees correction of any single-bit error and detection of any
double-bit error. The project does not claim reliable classification of
arbitrary errors involving three or more bits.

### 7.3 Data ECC error policy

| Line state | Error | Required behavior |
|---|---|---|
| Clean | Single-bit | Correct, rewrite corrected codeword, return data |
| Dirty | Single-bit | Correct, rewrite corrected codeword, return data |
| Clean | Double-bit | Invalidate line, return `resp_uncorrectable_err` |
| Dirty | Double-bit | Preserve line, return `resp_uncorrectable_err` and `resp_fatal_err` |

A clean corrupted line can be recovered by a later retry and refill. A dirty
corrupted line contains data that may not exist in lower memory, so silently
invalidating it would cause data loss.

Before writing back a dirty victim, all eight protected words must be decoded.
Reuse one decoder and inspect one word per cycle while building the 256-bit
writeback buffer. Single-bit errors are corrected in the outgoing line. Any
uncorrectable word aborts the writeback and produces a fatal response.

### 7.4 Tag parity error policy

Parity is checked before a tag participates in hit detection.

| Line state | Required behavior |
|---|---|
| Invalid | Ignore stored tag and parity |
| Clean and parity-failed | Invalidate the line, abort the request, and report `resp_tag_parity_err` |
| Dirty and parity-failed | Preserve the line and report `resp_tag_parity_err` plus `resp_fatal_err` |

After a clean parity-failed line is invalidated, the requester may retry the
operation. The retry will perform a normal lookup and refill if necessary. A
dirty parity-failed line cannot be written back safely because its original
address is no longer trustworthy.

Valid and dirty metadata protection is outside the project scope and must be
listed as a limitation.

### 7.5 Lower-memory error policy

If a refill or writeback receives `mem_resp_error`, abort the current
transaction and return `resp_fatal_err`. Do not install a failed refill and do
not clear the dirty bit after a failed writeback.

---

## 8. Controller FSM

A recommended state organization is:

```text
IDLE
  -> LOOKUP_READ

LOOKUP_READ
  -> LOOKUP_EVALUATE

LOOKUP_EVALUATE
  -> READ_DATA
  -> WRITE_HIT
  -> SELECT_VICTIM
  -> TAG_ERROR

READ_DATA
  -> READ_ECC

READ_ECC
  -> ECC_REWRITE
  -> RESPONSE
  -> ERROR_RESPONSE

SELECT_VICTIM
  -> VICTIM_READ
  -> REFILL_REQUEST

VICTIM_READ
  -> VICTIM_ECC_CHECK

VICTIM_ECC_CHECK
  -> VICTIM_READ for the next word
  -> WRITEBACK_REQUEST
  -> ERROR_RESPONSE

WRITEBACK_REQUEST
  -> WRITEBACK_WAIT

WRITEBACK_WAIT
  -> REFILL_REQUEST

REFILL_REQUEST
  -> REFILL_WAIT

REFILL_WAIT
  -> INSTALL

INSTALL
  -> repeat for each word
  -> LOOKUP_READ

ECC_REWRITE / WRITE_HIT / TAG_ERROR
  -> RESPONSE

RESPONSE / ERROR_RESPONSE
  -> IDLE
```

`LOOKUP_READ` and `READ_DATA` account for synchronous FPGA memory reads.
`VICTIM_READ`, `VICTIM_ECC_CHECK`, and `INSTALL` iterate over the eight words
in a line so the design can reuse one ECC decoder and one encoder instead of
replicating eight of each. States may be combined if timing remains clear, but
the externally visible handshake and error behavior must remain unchanged.

---

## 9. RTL File Structure

```text
rtl/
  cache/
    cache_top.v             Structural top-level integration
    cache_controller.v      Blocking controller FSM
    tag_array.v             Tags, valid/dirty bits, and tag parity
    data_array.v            Protected word storage
    comparator.v            Valid/parity-clean tag comparison
    replacement_unit.v      Direct-mapped, 2-way, and 4-way pseudo-LRU
    writeback_buffer.v      Corrected dirty-victim line storage
  ecc/
    hamming_encoder.v       Fixed (39,32) SECDED encoder
    hamming_decoder.v       Syndrome, correction, and classification

tb/
  common/
    driver.sv               Reusable request-generation tasks
    scoreboard.sv           Reference checking
    coverage_tracker.sv     Icarus-compatible coverage counters
    protocol_checker.sv     Procedural interface checks
    fault_injector.sv       Simulation-only stored-bit corruption
  models/
    backing_memory_model.sv Variable-latency lower-memory model
  tests/
    tb_smoke.sv             Basic reset/hit/miss test
    tb_writeback.sv         Dirty eviction test
    tb_ecc.sv               ECC and parity test
    tb_random.sv            Seeded randomized regression

fpga/
  rtl/
    zynq_cache_demo_top.v   Programmable-logic demonstration top
    self_test_engine.v      Deterministic transaction sequence
    bram_backing_memory.v   Line-oriented backing-memory model
    debug_fault_injector.v  Test-only ECC corruption path
  constraints/
    zynq_cache_demo.xdc     Board clock and pin constraints
  tcl/
    run_impl.tcl            Synthesis, place, route, and reports
    run_matrix.tcl          Configurations A-D
    run_power.tcl           Activity-based power reporting

scripts/
  check_tools.sh           Local tool availability check
  run_sim.sh               Icarus compile/run helper

docs/
  project_plan.md
  architecture.md
  verification_plan.md
  fpga_results.md

build/                    Ignored simulator executables and waves
reports/                  Ignored generated regression/FPGA reports
```

The test-only corruption path must be disabled for resource/timing comparisons
unless a separate report explicitly measures its overhead.

---

## 10. Verification Plan

### 10.1 Reference model

The scoreboard must track:

- Byte-addressable backing memory
- Cache-valid state
- Cached tag and data values
- Dirty data that has not yet reached backing memory
- Expected replacement decisions
- Expected processor responses and error flags

The backing-memory model should apply deterministic pseudo-random latency and
backpressure using a recorded random seed.

### 10.2 Directed tests

- Reset leaves all lines invalid.
- First read to an address misses and refills.
- Repeated read hits and returns the same data.
- Write hit changes cache data and sets dirty.
- Write miss refills, writes, and sets dirty.
- Dirty victim writes back before refill.
- Invalid way is selected before pseudo-LRU.
- Each way is selected as a pseudo-LRU victim.
- Processor request and response backpressure hold signals stable.
- Memory request and response backpressure hold signals stable.
- Memory errors do not install or discard data incorrectly.

### 10.3 ECC and parity tests

- No-error read
- Flip each of the 32 data positions individually
- Flip each Hamming parity position individually
- Flip the overall parity position
- Representative pairs of flipped bits
- Single-bit correction on a clean line
- Single-bit correction on a dirty line
- Double-bit error on a clean line
- Double-bit error on a dirty line
- Tag parity error on a clean line
- Tag parity error on a dirty line
- Single-bit correction during dirty writeback
- Double-bit detection before dirty writeback

### 10.4 Procedural checks

The initial Icarus regression implements these as clocked checks that call
`$error` or `$fatal`. Equivalent concurrent SVA may be added later for Vivado
without replacing the portable checks.

- At most one hit way is selected.
- Dirty is never set when valid is clear.
- `req_ready` is low while a request is outstanding.
- Processor response fields remain stable under backpressure.
- Memory request fields remain stable under backpressure.
- A dirty victim is not overwritten before successful writeback.
- A failed refill is not installed.
- A failed writeback does not clear dirty.
- Uncorrectable data is never presented as valid read data.
- Fatal dirty-line errors do not invalidate the affected line.

### 10.5 Functional coverage

Use explicit counters and cross-counters so the initial coverage model remains
portable to Icarus Verilog. The regression must print a summary and fail when a
required bin remains unhit.

- Read hit, read miss, write hit, and write miss
- Clean and dirty victim selection
- Invalid-way selection
- Every way selected for replacement
- Every word offset accessed
- Request and response backpressure
- Refill and writeback latency ranges
- ECC no-error, correctable, uncorrectable, and parity-only cases
- Clean/dirty cross coverage for ECC and tag parity errors
- Direct-mapped, 2-way, and 4-way configurations

### 10.6 Regression requirements

- All tests run from a single batch command.
- Tests compile with `iverilog -g2012` and execute with `vvp`.
- Failing tests produce a VCD file that can be opened in GTKWave.
- Random seeds are printed and saved.
- Failing seeds can be replayed.
- Procedural protocol and architectural checks fail the regression.
- The scoreboard reports zero mismatches.
- Coverage-counter summaries are generated by script.
- Simulation logs and reports are stored outside source directories.

---

## 11. Zynq-7000 FPGA Implementation

### 11.1 Default target

Use the following default part unless the available board requires another
Zynq-7000 device:

```text
xc7z020clg400-1
```

This corresponds to a commonly available Zynq-7020 device. The exact board,
part, Vivado version, clock constraint, and implementation strategy must be
recorded with every result.

### 11.2 Programmable-logic architecture

The FPGA demonstration should contain:

```text
Zynq processing system
  -> FCLK_CLK0 and synchronized reset only

Programmable logic
  -> deterministic self-test engine
  -> cache controller
  -> BRAM-backed lower-memory model
  -> pass/fail and performance counters
  -> optional ILA probes
```

The initial implementation does not require an AXI data path. The Zynq
processing system supplies a stable programmable-logic clock and reset. The
self-test engine drives the cache's native request interface, and the backing
memory uses the cache's native line interface.

This arrangement demonstrates the RTL on real hardware without introducing an
AXI bridge or pretending that the design is the ARM processor's cache.

### 11.3 Clock and reset

- Generate or configure `FCLK_CLK0` at 100 MHz.
- Apply a 10 ns clock constraint.
- Synchronize reset deassertion into the programmable-logic clock domain.
- Use one clock domain for the cache, test engine, and backing memory.
- Add no clock-domain crossing logic unless the board wrapper requires it.

### 11.4 FPGA memory inference

- Code the data and tag arrays with synchronous reads so Vivado can infer FPGA
  memories.
- Check the synthesis log and utilization hierarchy to confirm whether storage
  maps to block RAM, distributed RAM, or flip-flops.
- Do not force every array to block RAM if its access pattern is incompatible.
- Reset valid bits rather than clearing every data and tag entry.
- Keep the RAM coding style identical across comparison runs.

A 39-bit ECC word does not necessarily consume exactly 21.875% more FPGA
memory resources than a 32-bit word because block RAM widths and depths are
discrete. Report both theoretical bit overhead and observed FPGA resource
overhead.

### 11.5 Hardware self-test sequence

The deterministic self-test should demonstrate:

1. Cold read miss and refill.
2. Repeated read hit.
3. Write hit and dirty-bit update.
4. Conflicting accesses that fill all ways.
5. Dirty victim writeback.
6. Verification that backing memory received dirty data.
7. Test-only single-bit injection and correction.
8. Test-only double-bit injection and error reporting.
9. Final pass/fail indication and counters.

Useful observable signals include:

- Current FSM state
- Request and response handshakes
- Hit and miss pulses
- Selected set and way
- Refill and writeback pulses
- Correctable, uncorrectable, tag-parity, and fatal-error pulses
- Test step number
- Final pass/fail status

Use ILA only for observability. The self-test must determine pass or fail
without requiring manual waveform interpretation.

---

## 12. Reproducible Vivado Study

### 12.1 Configurations

All configurations use the same 16 KiB data capacity, 32-byte line size,
target part, clock, constraints, workload, and tool settings.

| Config | Ways | SECDED | Purpose |
|---|---:|---:|---|
| A | 1 | Off | Direct-mapped baseline |
| B | 2 | Off | Cost of 2-way associativity |
| C | 4 | Off | Cost of 4-way associativity |
| D | 4 | On | Incremental ECC cost |

Tag parity should remain enabled in all configurations unless a separate,
clearly labeled experiment isolates it.

### 12.2 Required flow

For every configuration:

1. Elaborate the configured RTL.
2. Run behavioral regression.
3. Run Vivado synthesis.
4. Run `opt_design`.
5. Run placement.
6. Run routing.
7. Verify routing completion and timing constraints.
8. Generate hierarchical utilization.
9. Generate post-route timing summary.
10. Generate power using the same switching-activity workload.
11. Save reports, logs, tool version, part, and configuration parameters.

Post-route timing is the primary timing result. Synthesis-only timing may be
included but must be labeled as estimated.

### 12.3 Metrics

| Config | LUTs | FFs | BRAM18/36 | Post-route delay | WNS at 100 MHz | Estimated Fmax | Estimated power |
|---|---:|---:|---:|---:|---:|---:|---:|
| A | | | | | | | |
| B | | | | | | | |
| C | | | | | | | |
| D | | | | | | | |

Also report:

- ECC storage-bit overhead
- Observed BRAM overhead
- Comparator and output-multiplexer LUT growth with associativity
- ECC encoder/decoder resource contribution
- Whether the critical path passes through tag comparison, way selection, ECC
  decode, or another block
- Hit and miss counts from one fixed workload

Estimated Fmax should be obtained with a documented clock-constraint sweep or
clearly identified as an approximation. It must not be presented as measured
hardware frequency unless the design was exercised successfully at that
frequency.

### 12.4 Power methodology

- Use the same workload and duration for all configurations.
- Generate switching activity from simulation when supported.
- Record whether SAIF-based or vectorless estimation was used.
- Report Vivado's power-confidence level.
- Label the result as estimated on-chip FPGA power.
- Do not compare power numbers produced with different activity assumptions.

### 12.5 Reproducibility requirements

- Store all Tcl scripts in Git.
- Use one command to regenerate configurations A-D.
- Record the Vivado version and target part.
- Record synthesis and implementation strategies.
- Keep source RTL identical and change only top-level parameters.
- Use fixed simulation seeds for the comparison workload.
- Preserve raw reports and generate the summary table from those reports.
- Do not manually transcribe values when a script can extract them.

---

## 13. Development Phases

### Phase 0 - Specification and setup

- [ ] Create `rtl/`, `tb/`, `fpga/`, `scripts/`, `docs/`, and `reports/`
- [ ] Freeze processor and memory interfaces
- [ ] Document parameter legality and PLRU bit convention
- [ ] Create batch lint and simulation commands

### Phase 1 - Blocking cache without ECC

- [ ] Implement tag and data arrays
- [ ] Implement hit comparison
- [ ] Implement invalid-way-first pseudo-LRU
- [ ] Implement read hit, write hit, miss, refill, and dirty writeback
- [ ] Verify direct-mapped, 2-way, and 4-way modes

### Phase 2 - Base verification

- [ ] Build backing-memory model and scoreboard
- [ ] Add deterministic and randomized tests
- [ ] Add interface and data-integrity procedural checks
- [ ] Close base coverage-counter goals

### Phase 3 - ECC and tag parity

- [ ] Implement and unit-test `(39,32)` encoder and decoder
- [ ] Integrate encode on refill and write
- [ ] Integrate decode on read and writeback
- [ ] Add correction-on-access
- [ ] Implement clean/dirty ECC error policies
- [ ] Implement clean/dirty tag-parity policies
- [ ] Complete fault-injection regression

### Phase 4 - Vivado implementation

- [ ] Confirm RAM inference
- [ ] Create clock and timing constraints
- [ ] Implement configurations A-D
- [ ] Generate post-route utilization and timing reports
- [ ] Generate activity-based power estimates
- [ ] Produce reproducible comparison tables

### Phase 5 - Zynq-7000 demonstration

- [ ] Create processing-system clock/reset block design
- [ ] Implement BRAM backing memory
- [ ] Implement deterministic self-test engine
- [ ] Add optional ILA probes
- [ ] Generate bitstream
- [ ] Run hardware demonstration and record pass/fail evidence

### Phase 6 - Documentation

- [ ] Finalize architecture and verification documents
- [ ] Record limitations honestly
- [ ] Add FPGA results and critical-path analysis
- [ ] Finalize resume bullets only after results exist

---

## 14. Deliverables

- Verilog cache RTL
- Icarus-compatible SystemVerilog self-checking testbench
- Procedural protocol checks and functional coverage counters
- ECC and tag-parity fault-injection results
- Vivado Tcl automation
- Zynq-7000 bitstream and hardware self-test
- Raw synthesis, implementation, timing, utilization, and power reports
- Generated comparison table and plots
- Architecture, verification, and FPGA-results documentation

---

## 15. Resume Bullets

Use measured values only after the implementation is complete.

> Designed a parameterized direct-mapped/2-way/4-way cache controller in
> Verilog with write-back allocation, invalid-way-first pseudo-LRU replacement,
> and dirty-line eviction; verified aligned read/write, refill, backpressure,
> and writeback behavior using a self-checking SystemVerilog testbench.

> Added per-word SECDED `(39,32)` protection and tag parity with explicit
> clean/dirty recovery policies; verified single-bit correction and double-bit
> detection through fault injection, procedural checks, and functional
> coverage counters.

> Implemented the design in AMD Vivado for a Zynq-7000 FPGA and compared four
> cache configurations, measuring LUT, flip-flop, BRAM, post-route timing, and
> estimated power overheads of associativity and ECC.

Replace general phrases with actual results, for example:

> Increasing associativity from direct-mapped to 4-way changed LUT utilization
> by X%, while SECDED added Y LUTs and Z BRAMs and changed the post-route
> critical path by W ns on the selected Zynq-7000 device.

---

## 16. Interview Preparation

Be prepared to explain:

- Why the cache is deliberately blocking
- Why write-back/write-allocate was selected
- Why invalid ways are chosen before pseudo-LRU victims
- How the four-way pseudo-LRU tree bits are interpreted and updated
- Why SECDED is used instead of SEC or parity-only data protection
- The exact `(39,32)` syndrome and overall-parity truth table
- Why a dirty uncorrectable line cannot simply be invalidated and refetched
- Why dirty tag-parity failure is fatal without stronger tag protection
- Why only aligned 32-bit writes are supported
- Why synchronous RAM coding matters on an FPGA
- Why ECC bit overhead and FPGA BRAM overhead are not necessarily equal
- Why post-route timing is more meaningful than synthesis-only timing
- How switching activity was controlled for power comparisons
- The actual measured FPGA results and the limitations of those results

The strongest version of this project is not the version with the most
features. It is the version whose interfaces, state transitions, error cases,
verification evidence, and FPGA measurements are complete and defensible.
