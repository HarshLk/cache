# RTL Architecture and Interface Contract

## 1. Purpose

This document freezes the interfaces and timing assumptions for the blocking
cache. Production RTL uses Verilog-2001 style; tests may use the
Icarus-compatible SystemVerilog subset compiled with `iverilog -g2012`.

## 2. Design Rules

- One synthesizable module per `.v` file.
- `cache_top.v` contains structural integration, not controller state.
- All state changes on the rising edge of `clk`.
- Reset is active-low and synchronous.
- Way selections use one-hot vectors, including the `WAYS=1` configuration.
- Tag buses are flattened for Verilog-2001 compatibility.
- Supported associativities are 1, 2, and 4 ways.
- Processor data and stored words are fixed at 32 bits.
- The core contains no board primitive or AXI dependency.

## 3. Geometry and Parameter Ownership

| Parameter | Default | Owner |
|---|---:|---|
| `ADDR_WIDTH` | 32 | `cache_top` external interface |
| `CACHE_BYTES` | 16384 | `cache_top` configuration |
| `LINE_BYTES` | 32 | `cache_top` configuration |
| `WAYS` | 4 | `cache_top` configuration |
| `TAG_PARITY_ENABLE` | 1 | `cache_top` configuration |
| `WORD_WIDTH` | 32 | Fixed architectural width |

`cache_top` derives:

```text
LINE_WIDTH       = LINE_BYTES * 8
WORDS_PER_LINE   = LINE_BYTES / 4
SETS             = CACHE_BYTES / (LINE_BYTES * WAYS)
SET_INDEX_WIDTH  = log2(SETS)
WORD_INDEX_WIDTH = log2(WORDS_PER_LINE)
OFFSET_WIDTH     = log2(LINE_BYTES)
TAG_WIDTH        = ADDR_WIDTH - SET_INDEX_WIDTH - OFFSET_WIDTH
```

The current line-memory protocol requires `LINE_WIDTH=256`. Cache size, line
size, number of sets, and words per line must form legal power-of-two geometry.
Internal modules receive derived widths and do not independently recalculate
the cache geometry.

## 4. External Protocol

### 4.1 Processor interface

```verilog
input  wire                  req_valid;
output wire                  req_ready;
input  wire                  req_write;
input  wire [ADDR_WIDTH-1:0] req_addr;
input  wire [31:0]           req_wdata;

output wire                  resp_valid;
input  wire                  resp_ready;
output wire [31:0]           resp_rdata;
output wire                  resp_tag_parity_err;
output wire                  resp_fatal_err;
```

A request transfers when `req_valid && req_ready` is true on a rising edge.
Only one request may be in progress. Requests must be 32-bit aligned.

A response transfers when `resp_valid && resp_ready` is true. Every response
field remains stable under response backpressure. Writes also receive a
completion response. Read data is usable only when neither error flag is set.

`resp_tag_parity_err` reports corrupted valid tag metadata. `resp_fatal_err`
reports a lower-memory failure or an internal multiple-hit invariant failure.

### 4.2 Lower-memory interface

```verilog
output wire                  mem_req_valid;
input  wire                  mem_req_ready;
output wire                  mem_req_write;
output wire [ADDR_WIDTH-1:0] mem_req_addr;
output wire [255:0]          mem_req_wdata;

input  wire                  mem_resp_valid;
output wire                  mem_resp_ready;
input  wire [255:0]          mem_resp_rdata;
input  wire                  mem_resp_error;
```

This interface transfers aligned 32-byte lines and allows one outstanding
transaction. Read and write requests both receive responses. Request fields
remain stable until accepted; response stability is the memory model's
responsibility while `mem_resp_valid && !mem_resp_ready`.

## 5. Module Interfaces

### 5.1 `cache_top`

File: `rtl/cache/cache_top.v`

```verilog
module cache_top #(
    parameter ADDR_WIDTH        = 32,
    parameter CACHE_BYTES       = 16384,
    parameter LINE_BYTES        = 32,
    parameter WAYS              = 4,
    parameter TAG_PARITY_ENABLE = 1
) (
    input  wire                  clk,
    input  wire                  reset_n,
    input  wire                  req_valid,
    output wire                  req_ready,
    input  wire                  req_write,
    input  wire [ADDR_WIDTH-1:0] req_addr,
    input  wire [31:0]           req_wdata,
    output wire                  resp_valid,
    input  wire                  resp_ready,
    output wire [31:0]           resp_rdata,
    output wire                  resp_tag_parity_err,
    output wire                  resp_fatal_err,
    output wire                  mem_req_valid,
    input  wire                  mem_req_ready,
    output wire                  mem_req_write,
    output wire [ADDR_WIDTH-1:0] mem_req_addr,
    output wire [255:0]          mem_req_wdata,
    input  wire                  mem_resp_valid,
    output wire                  mem_resp_ready,
    input  wire [255:0]          mem_resp_rdata,
    input  wire                  mem_resp_error
);
```

### 5.2 `comparator`

File: `rtl/cache/comparator.v`

```verilog
module comparator #(
    parameter WAYS              = 4,
    parameter TAG_WIDTH         = 20,
    parameter TAG_PARITY_ENABLE = 1
) (
    input  wire [WAYS*TAG_WIDTH-1:0] stored_tags,
    input  wire [WAYS-1:0]           stored_valid,
    input  wire [WAYS-1:0]           stored_tag_parity,
    input  wire [TAG_WIDTH-1:0]      request_tag,
    output reg  [WAYS-1:0]           hit_vector,
    output reg                       hit_any,
    output reg                       hit_multiple,
    output reg  [WAYS-1:0]           parity_error_vector,
    output reg                       parity_error_any
);
```

Only valid ways participate. A parity-failed valid tag reports an error and
cannot hit. When parity is disabled, error outputs remain zero and parity does
not suppress a hit.

### 5.3 `tag_array`

File: `rtl/cache/tag_array.v`

```verilog
module tag_array #(
    parameter SETS            = 128,
    parameter WAYS            = 4,
    parameter TAG_WIDTH       = 20,
    parameter SET_INDEX_WIDTH = 7
) (
    input  wire                       clk,
    input  wire                       reset_n,
    input  wire                       lookup_en,
    input  wire [SET_INDEX_WIDTH-1:0] lookup_set,
    output reg  [WAYS*TAG_WIDTH-1:0]  lookup_tags,
    output reg  [WAYS-1:0]            lookup_valid,
    output reg  [WAYS-1:0]            lookup_dirty,
    output reg  [WAYS-1:0]            lookup_parity,
    input  wire                       meta_write_en,
    input  wire [SET_INDEX_WIDTH-1:0] meta_write_set,
    input  wire [WAYS-1:0]            meta_write_way,
    input  wire [TAG_WIDTH-1:0]       meta_write_tag,
    input  wire                       meta_write_valid,
    input  wire                       meta_write_dirty,
    input  wire                       meta_write_parity
);
```

Lookup and write are synchronous. A lookup returns all ways of one set after
the active edge and holds outputs when disabled. Reset clears valid and dirty
metadata but does not reset tag or parity storage. An invalid write cannot
leave dirty set.

### 5.4 `data_array`

File: `rtl/cache/data_array.v`

```verilog
module data_array #(
    parameter SETS             = 128,
    parameter WAYS             = 4,
    parameter WORDS_PER_LINE   = 8,
    parameter SET_INDEX_WIDTH  = 7,
    parameter WORD_INDEX_WIDTH = 3
) (
    input  wire                        clk,
    input  wire                        read_en,
    input  wire [SET_INDEX_WIDTH-1:0]  read_set,
    input  wire [WAYS-1:0]             read_way,
    input  wire [WORD_INDEX_WIDTH-1:0] read_word,
    output reg  [31:0]                 read_data,
    input  wire                        write_en,
    input  wire [SET_INDEX_WIDTH-1:0]  write_set,
    input  wire [WAYS-1:0]             write_way,
    input  wire [WORD_INDEX_WIDTH-1:0] write_word,
    input  wire [31:0]                 write_data
);
```

The flattened memory index is `((set * WAYS) + way) * WORDS_PER_LINE + word`.
Reads and writes are synchronous and one-hot by way. The output holds when
`read_en=0`. Memory and `read_data` are not reset. Same-address simultaneous
read/write is prohibited by the controller contract.

### 5.5 `replacement_unit`

File: `rtl/cache/replacement_unit.v`

```verilog
module replacement_unit #(
    parameter SETS            = 128,
    parameter WAYS            = 4,
    parameter SET_INDEX_WIDTH = 7
) (
    input  wire                       clk,
    input  wire                       reset_n,
    input  wire [SET_INDEX_WIDTH-1:0] query_set,
    input  wire [WAYS-1:0]            query_valid,
    output reg  [WAYS-1:0]            victim_way,
    input  wire                       update_en,
    input  wire [SET_INDEX_WIDTH-1:0] update_set,
    input  wire [WAYS-1:0]            update_way
);
```

Victim selection is combinational and chooses the lowest invalid way before
consulting pseudo-LRU state. Updates occur after a hit or completed refill.

### 5.6 `writeback_buffer`

File: `rtl/cache/writeback_buffer.v`

```verilog
module writeback_buffer #(
    parameter ADDR_WIDTH       = 32,
    parameter WORDS_PER_LINE   = 8,
    parameter WORD_INDEX_WIDTH = 3
) (
    input  wire                        clk,
    input  wire                        reset_n,
    input  wire                        begin_line,
    input  wire [ADDR_WIDTH-1:0]       line_addr_in,
    input  wire                        word_write_en,
    input  wire [WORD_INDEX_WIDTH-1:0] word_write_index,
    input  wire [31:0]                 word_write_data,
    input  wire                        commit_line,
    input  wire                        consume_line,
    output reg                         line_valid,
    output reg  [ADDR_WIDTH-1:0]       line_addr_out,
    output reg  [255:0]                line_data_out
);
```

`begin_line` captures an aligned address and clears validity. Word writes are
independent from valid-state control. `commit_line` marks a complete line;
`consume_line` clears validity after a successful acknowledgement.

### 5.7 `cache_controller`

File: `rtl/cache/cache_controller.v`

The exact controller ports are the processor and memory interfaces in Section
4 plus the tag-array, comparator, replacement, data-array, and writeback-buffer
ports shown in their module declarations. Its parameters are:

```verilog
parameter ADDR_WIDTH         = 32;
parameter LINE_BYTES        = 32;
parameter LINE_WIDTH        = 256;
parameter WAYS              = 4;
parameter TAG_WIDTH         = 20;
parameter SET_INDEX_WIDTH   = 7;
parameter WORD_INDEX_WIDTH  = 3;
parameter TAG_PARITY_ENABLE = 1;
```

All data-array controller ports are 32 bits. There are no codec ports or data
ECC response flags. The controller owns the request and response registers,
FSM, selected way, refill buffer, word counter, and error accumulation. A
multiple tag hit is a fatal invariant failure.

## 6. Tag Parity Convention

Tags use even parity:

```text
tag_parity = XOR reduction of every tag bit
XOR(tag, tag_parity) = 0 for valid uncorrupted metadata
```

Only valid ways are checked. A parity-bad clean way is invalidated, its dirty
bit remains clear, and the request completes with `resp_tag_parity_err`.
Multiple clean parity failures are invalidated one way per cycle. A parity-bad
dirty way is preserved and completes with both `resp_tag_parity_err` and
`resp_fatal_err`; its untrusted tag must not be used as a writeback address.
When `TAG_PARITY_ENABLE=0`, stored parity cannot affect behavior and the
tag-parity response flag remains zero.

## 7. Pseudo-LRU Convention

The state bit names the direction to evict next. Direct-mapped mode always
selects its only way. Two-way mode uses `0` for way 0 LRU and `1` for way 1
LRU; accessing a way points the state at the other way.

Four-way mode stores three bits:

```text
state[0]: choose ways 0/1 (0) or ways 2/3 (1)
state[1]: choose way 0 (0) or way 1 (1)
state[2]: choose way 2 (0) or way 3 (1)
```

An access updates the root away from the accessed subtree and updates that
subtree away from the accessed way. The other child bit is unchanged.

## 8. Reset Contract

Synchronous active-low reset clears controller state, request/response
validity, tag valid and dirty bits, pseudo-LRU state, and writeback validity.
It does not clear tag bits, tag parity bits, data memory, or writeback data.
Invalid metadata prevents uninitialized storage from becoming architectural.

The lower-memory model aborts pending transactions on reset but retains its
stored contents, matching an external memory that outlives a cache reset.

## 9. Timing Examples

### 9.1 Read hit

| Cycle | Event |
|---:|---|
| 0 | Request handshake and capture |
| 1 | Synchronous tag lookup issued |
| 2 | Tags evaluated and selected data read issued |
| 3 | Data captured |
| 4 | Response asserted and held until accepted |

### 9.2 Write hit

| Cycle | Event |
|---:|---|
| 0 | Request handshake and capture |
| 1 | Synchronous tag lookup issued |
| 2 | Hit evaluated; word and dirty metadata written |
| 3 | Completion response asserted |

### 9.3 Clean miss

The cache selects a victim, issues one aligned line read, installs eight
32-bit words one per cycle, writes clean valid metadata and tag parity, updates
replacement state, then replays the original request.

### 9.4 Dirty miss

The cache reads all eight victim words into the writeback buffer, commits the
assembled line, waits for a successful write acknowledgement, requests the
refill, installs it, and replays the original request. The victim is not
overwritten before writeback acknowledgement. A failed writeback or refill
returns `resp_fatal_err` and does not report usable data.

## 10. Testbench Contract

Every test top must accept and print `+SEED=<integer>`, support optional
`+VCD=<path>`, contain a finite timeout, use `$fatal` for failures, print a
clear `TEST_PASS`, and avoid unsupported UVM, covergroup, or concurrent-SVA
features. Randomized integration tests compare processor-visible completions
against an independent memory reference rather than reproducing cache internals.

## 11. Architecture Diagrams

### 11.1 Cache datapath

```mermaid
flowchart LR
    CPU[Processor request/response] <--> CTRL[Blocking controller]
    CTRL --> TAGS[Synchronous tag array]
    TAGS --> CMP[Tag comparator and parity check]
    CMP --> CTRL
    CTRL --> DATA[Synchronous 32-bit data array]
    DATA --> CTRL
    CTRL <--> REPL[Invalid-first tree pseudo-LRU]
    DATA --> WB[Writeback buffer]
    CTRL --> WB
    WB --> CTRL
    CTRL <--> MEM[256-bit lower-memory interface]
```

### 11.2 Controller state machine

```mermaid
stateDiagram-v2
    [*] --> IDLE
    IDLE --> LOOKUP_READ: request accepted
    LOOKUP_READ --> LOOKUP_EVALUATE
    LOOKUP_EVALUATE --> READ_DATA: read hit
    LOOKUP_EVALUATE --> WRITE_HIT: write hit
    LOOKUP_EVALUATE --> VICTIM_BEGIN: dirty miss
    LOOKUP_EVALUATE --> REFILL_REQUEST: clean miss
    LOOKUP_EVALUATE --> TAG_ERROR: clean tag-parity error
    LOOKUP_EVALUATE --> RESPONSE: dirty tag error or multiple hit
    READ_DATA --> READ_RETURN
    READ_RETURN --> RESPONSE
    WRITE_HIT --> RESPONSE
    VICTIM_BEGIN --> VICTIM_READ
    VICTIM_READ --> VICTIM_CAPTURE
    VICTIM_CAPTURE --> VICTIM_READ: more words
    VICTIM_CAPTURE --> WRITEBACK_REQUEST: line complete
    WRITEBACK_REQUEST --> WRITEBACK_WAIT: request accepted
    WRITEBACK_WAIT --> REFILL_REQUEST: acknowledgement
    WRITEBACK_WAIT --> RESPONSE: memory error
    REFILL_REQUEST --> REFILL_WAIT: request accepted
    REFILL_WAIT --> INSTALL: refill data
    REFILL_WAIT --> RESPONSE: memory error
    INSTALL --> INSTALL: more words
    INSTALL --> LOOKUP_READ: line complete; replay
    TAG_ERROR --> TAG_ERROR: more corrupt clean ways
    TAG_ERROR --> RESPONSE: invalidation complete
    RESPONSE --> IDLE: response accepted
```
