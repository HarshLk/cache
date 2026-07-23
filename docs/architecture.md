# RTL Architecture and Interface Contract

## 1. Purpose

This document freezes the interfaces and timing assumptions for the first
implementation of the cache controller. RTL modules and tests must follow this
contract. Interface changes should be made here before dependent modules are
modified.

The production design uses Verilog-2001 style RTL. Testbenches may use the
Icarus-compatible SystemVerilog subset enabled by `iverilog -g2012`.

## 2. Design Rules

- One synthesizable module per `.v` file.
- `cache_top.v` is structural integration only.
- All state uses the rising edge of `clk`.
- Reset is active-low and synchronous.
- Sequential blocks use nonblocking assignments.
- Combinational blocks use blocking assignments and complete defaults.
- All way selections are one-hot vectors of width `WAYS`. This avoids
  zero-width way indices when `WAYS=1`.
- Multi-way tag outputs are flattened because Verilog-2001 has no unpacked
  array ports.
- Only direct-mapped, 2-way, and 4-way configurations are supported.
- The core RTL contains no Zynq-specific primitive or AXI dependency.

## 3. Default Parameters

| Parameter | Default | Owner |
|---|---:|---|
| `ADDR_WIDTH` | 32 | `cache_top` external interface |
| `CACHE_BYTES` | 16384 | `cache_top` configuration |
| `LINE_BYTES` | 32 | `cache_top` configuration |
| `WAYS` | 4 | `cache_top` configuration |
| `ECC_ENABLE` | 1 | `cache_top` configuration |
| `TAG_PARITY_ENABLE` | 1 | `cache_top` configuration |
| `WORD_WIDTH` | 32 | Fixed architectural word width |
| `ECC_WIDTH` | 7 | Fixed SECDED overhead |
| `CODEWORD_WIDTH` | 39 | Fixed protected-word width |

`cache_top` derives and passes these values to internal modules:

```text
LINE_WIDTH       = LINE_BYTES * 8
WORDS_PER_LINE   = LINE_BYTES / 4
SETS             = CACHE_BYTES / (LINE_BYTES * WAYS)
SET_INDEX_WIDTH  = log2(SETS)
WORD_INDEX_WIDTH = log2(WORDS_PER_LINE)
OFFSET_WIDTH     = log2(LINE_BYTES)
TAG_WIDTH        = ADDR_WIDTH - SET_INDEX_WIDTH - OFFSET_WIDTH
STORED_WORD_WIDTH = ECC_ENABLE ? 39 : 32
```

Elaboration is legal only when:

- `WAYS` is 1, 2, or 4.
- `CACHE_BYTES` and `LINE_BYTES` are powers of two.
- `LINE_BYTES` is divisible by four.
- `SETS` and `WORDS_PER_LINE` are powers of two.
- `LINE_WIDTH` is 256 for the initial external memory interface.

Internal modules receive already-derived width parameters. They do not
recalculate cache geometry independently.

## 4. External Protocol

### 4.1 Processor request and response

```verilog
input  wire                  req_valid;
output wire                  req_ready;
input  wire                  req_write;
input  wire [ADDR_WIDTH-1:0] req_addr;
input  wire [31:0]           req_wdata;

output wire                  resp_valid;
input  wire                  resp_ready;
output wire [31:0]           resp_rdata;
output wire                  resp_correctable_err;
output wire                  resp_uncorrectable_err;
output wire                  resp_tag_parity_err;
output wire                  resp_fatal_err;
```

A request transfers on a rising edge where `req_valid && req_ready` is true.
The cache accepts one request and deasserts `req_ready` until its response is
accepted.

A response transfers where `resp_valid && resp_ready` is true. Every response
field remains stable while `resp_valid && !resp_ready`.

Only aligned 32-bit accesses are legal:

```text
req_addr[1:0] == 2'b00
```

Writes receive a completion response. `resp_rdata` is meaningful for reads
only. Corrected read data is usable when `resp_correctable_err` is the only
asserted error. Data is not usable with an uncorrectable, tag-parity, or fatal
error.

### 4.2 Lower-memory line interface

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

The lower-memory interface transfers one 32-byte line at a time.
`mem_req_addr[4:0]` is always zero. A refill is a read request and a dirty
eviction is a write request.

Only one memory transaction may be outstanding. A write request receives a
response acknowledgement even though `mem_resp_rdata` is unused. Request
fields remain stable while `mem_req_valid && !mem_req_ready`.

## 5. Module Interfaces

### 5.1 `cache_top`

File: `rtl/cache/cache_top.v`

```verilog
module cache_top #(
    parameter ADDR_WIDTH        = 32,
    parameter CACHE_BYTES       = 16384,
    parameter LINE_BYTES        = 32,
    parameter WAYS              = 4,
    parameter ECC_ENABLE        = 1,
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
    output wire                  resp_correctable_err,
    output wire                  resp_uncorrectable_err,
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

`cache_top` derives geometry, instantiates all core modules, and connects them.
It contains no controller state.

### 5.2 `hamming_encoder`

File: `rtl/ecc/hamming_encoder.v`

```verilog
module hamming_encoder (
    input  wire [31:0] data_in,
    output wire [38:0] codeword_out
);
```

The encoder is purely combinational and has no reset or enable.

### 5.3 `hamming_decoder`

File: `rtl/ecc/hamming_decoder.v`

```verilog
module hamming_decoder (
    input  wire [38:0] codeword_in,
    output wire [31:0] data_out,
    output wire [38:0] corrected_codeword,
    output wire        correctable_error,
    output wire        uncorrectable_error
);
```

The decoder is purely combinational. `data_out` is extracted from
`corrected_codeword`. Consumers must ignore `data_out` when
`uncorrectable_error` is asserted.

### 5.4 `comparator`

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

The comparator is combinational. A valid way with bad tag parity cannot assert
a hit. `hit_multiple` reports an invariant violation when more than one
parity-clean valid tag matches.

### 5.5 `tag_array`

File: `rtl/cache/tag_array.v`

```verilog
module tag_array #(
    parameter SETS            = 128,
    parameter WAYS            = 4,
    parameter TAG_WIDTH       = 20,
    parameter SET_INDEX_WIDTH = 7
) (
    input  wire                            clk,
    input  wire                            reset_n,

    input  wire                            lookup_en,
    input  wire [SET_INDEX_WIDTH-1:0]      lookup_set,
    output reg  [WAYS*TAG_WIDTH-1:0]       lookup_tags,
    output reg  [WAYS-1:0]                 lookup_valid,
    output reg  [WAYS-1:0]                 lookup_dirty,
    output reg  [WAYS-1:0]                 lookup_parity,

    input  wire                            meta_write_en,
    input  wire [SET_INDEX_WIDTH-1:0]      meta_write_set,
    input  wire [WAYS-1:0]                 meta_write_way,
    input  wire [TAG_WIDTH-1:0]            meta_write_tag,
    input  wire                            meta_write_valid,
    input  wire                            meta_write_dirty,
    input  wire                            meta_write_parity
);
```

The lookup port is synchronous. When `lookup_en` is high, the selected set is
captured on the rising edge and all way metadata appears after that edge.

Metadata writes also occur on the rising edge. `meta_write_way` must be one-hot.
The initial controller does not read and write the same set on the same edge.

Reset clears all valid and dirty bits. Stored tags and parity bits are not
reset because invalid entries are ignored.

### 5.6 `data_array`

File: `rtl/cache/data_array.v`

```verilog
module data_array #(
    parameter SETS              = 128,
    parameter WAYS              = 4,
    parameter WORDS_PER_LINE    = 8,
    parameter STORED_WORD_WIDTH = 39,
    parameter SET_INDEX_WIDTH   = 7,
    parameter WORD_INDEX_WIDTH  = 3
) (
    input  wire                               clk,

    input  wire                               read_en,
    input  wire [SET_INDEX_WIDTH-1:0]         read_set,
    input  wire [WAYS-1:0]                    read_way,
    input  wire [WORD_INDEX_WIDTH-1:0]        read_word,
    output reg  [STORED_WORD_WIDTH-1:0]       read_data,

    input  wire                               write_en,
    input  wire [SET_INDEX_WIDTH-1:0]         write_set,
    input  wire [WAYS-1:0]                    write_way,
    input  wire [WORD_INDEX_WIDTH-1:0]        write_word,
    input  wire [STORED_WORD_WIDTH-1:0]       write_data
);
```

Reads are synchronous and return one stored word after the active edge.
Writes occur on the active edge. `read_way` and `write_way` must be one-hot.
The controller does not request a read and write to the same stored word on
the same edge.

The data array has no reset. A word is read architecturally only when its line
is valid.

### 5.7 `replacement_unit`

File: `rtl/cache/replacement_unit.v`

```verilog
module replacement_unit #(
    parameter SETS            = 128,
    parameter WAYS            = 4,
    parameter SET_INDEX_WIDTH = 7
) (
    input  wire                         clk,
    input  wire                         reset_n,

    input  wire [SET_INDEX_WIDTH-1:0]   query_set,
    input  wire [WAYS-1:0]              query_valid,
    output reg  [WAYS-1:0]              victim_way,

    input  wire                         update_en,
    input  wire [SET_INDEX_WIDTH-1:0]   update_set,
    input  wire [WAYS-1:0]              update_way
);
```

Victim selection is combinational. The lowest-numbered invalid way is selected
before pseudo-LRU state is consulted. `victim_way` is one-hot.

State updates occur on the rising edge after a successful hit or completed
refill. Reset initializes pseudo-LRU state to zero.

### 5.8 `writeback_buffer`

File: `rtl/cache/writeback_buffer.v`

```verilog
module writeback_buffer #(
    parameter ADDR_WIDTH       = 32,
    parameter WORDS_PER_LINE   = 8,
    parameter WORD_INDEX_WIDTH = 3
) (
    input  wire                          clk,
    input  wire                          reset_n,

    input  wire                          begin_line,
    input  wire [ADDR_WIDTH-1:0]         line_addr_in,
    input  wire                          word_write_en,
    input  wire [WORD_INDEX_WIDTH-1:0]   word_write_index,
    input  wire [31:0]                   word_write_data,
    input  wire                          commit_line,
    input  wire                          consume_line,

    output reg                           line_valid,
    output reg  [ADDR_WIDTH-1:0]         line_addr_out,
    output reg  [255:0]                  line_data_out
);
```

`begin_line` captures the aligned victim address and clears `line_valid`.
The controller writes one corrected 32-bit word per cycle. `commit_line`
asserts `line_valid` only after all eight words have been written.
`consume_line` clears `line_valid` after a successful memory acknowledgement.

### 5.9 `cache_controller`

File: `rtl/cache/cache_controller.v`

The controller owns the request register, response register, FSM, refill
buffer, line-word counter, selected-way register, and error accumulation.

```verilog
module cache_controller #(
    parameter ADDR_WIDTH          = 32,
    parameter LINE_BYTES         = 32,
    parameter LINE_WIDTH         = 256,
    parameter WAYS               = 4,
    parameter TAG_WIDTH          = 20,
    parameter SET_INDEX_WIDTH    = 7,
    parameter WORD_INDEX_WIDTH   = 3,
    parameter STORED_WORD_WIDTH  = 39,
    parameter ECC_ENABLE         = 1,
    parameter TAG_PARITY_ENABLE  = 1
) (
    input  wire                              clk,
    input  wire                              reset_n,

    input  wire                              req_valid,
    output reg                               req_ready,
    input  wire                              req_write,
    input  wire [ADDR_WIDTH-1:0]             req_addr,
    input  wire [31:0]                       req_wdata,

    output reg                               resp_valid,
    input  wire                              resp_ready,
    output reg  [31:0]                       resp_rdata,
    output reg                               resp_correctable_err,
    output reg                               resp_uncorrectable_err,
    output reg                               resp_tag_parity_err,
    output reg                               resp_fatal_err,

    output reg                               mem_req_valid,
    input  wire                              mem_req_ready,
    output reg                               mem_req_write,
    output reg  [ADDR_WIDTH-1:0]             mem_req_addr,
    output reg  [LINE_WIDTH-1:0]             mem_req_wdata,
    input  wire                              mem_resp_valid,
    output reg                               mem_resp_ready,
    input  wire [LINE_WIDTH-1:0]             mem_resp_rdata,
    input  wire                              mem_resp_error,

    output reg                               tag_lookup_en,
    output reg  [SET_INDEX_WIDTH-1:0]        tag_lookup_set,
    input  wire [WAYS*TAG_WIDTH-1:0]         tag_lookup_tags,
    input  wire [WAYS-1:0]                   tag_lookup_valid,
    input  wire [WAYS-1:0]                   tag_lookup_dirty,
    input  wire [WAYS-1:0]                   tag_lookup_parity,

    output reg                               tag_meta_write_en,
    output reg  [SET_INDEX_WIDTH-1:0]        tag_meta_write_set,
    output reg  [WAYS-1:0]                   tag_meta_write_way,
    output reg  [TAG_WIDTH-1:0]              tag_meta_write_tag,
    output reg                               tag_meta_write_valid,
    output reg                               tag_meta_write_dirty,
    output reg                               tag_meta_write_parity,

    output reg  [TAG_WIDTH-1:0]              compare_request_tag,
    input  wire [WAYS-1:0]                   compare_hit_vector,
    input  wire                              compare_hit_any,
    input  wire                              compare_hit_multiple,
    input  wire [WAYS-1:0]                   compare_parity_error_vector,
    input  wire                              compare_parity_error_any,

    output reg  [SET_INDEX_WIDTH-1:0]        replacement_query_set,
    output reg  [WAYS-1:0]                   replacement_query_valid,
    input  wire [WAYS-1:0]                   replacement_victim_way,
    output reg                               replacement_update_en,
    output reg  [SET_INDEX_WIDTH-1:0]        replacement_update_set,
    output reg  [WAYS-1:0]                   replacement_update_way,

    output reg                               data_read_en,
    output reg  [SET_INDEX_WIDTH-1:0]        data_read_set,
    output reg  [WAYS-1:0]                   data_read_way,
    output reg  [WORD_INDEX_WIDTH-1:0]       data_read_word,
    input  wire [STORED_WORD_WIDTH-1:0]      data_read_data,

    output reg                               data_write_en,
    output reg  [SET_INDEX_WIDTH-1:0]        data_write_set,
    output reg  [WAYS-1:0]                   data_write_way,
    output reg  [WORD_INDEX_WIDTH-1:0]       data_write_word,
    output reg  [STORED_WORD_WIDTH-1:0]      data_write_data,

    output reg  [31:0]                       ecc_encode_data,
    input  wire [38:0]                       ecc_encode_codeword,
    output reg  [38:0]                       ecc_decode_codeword,
    input  wire [31:0]                       ecc_decode_data,
    input  wire [38:0]                       ecc_corrected_codeword,
    input  wire                              ecc_correctable_error,
    input  wire                              ecc_uncorrectable_error,

    output reg                               wb_begin_line,
    output reg  [ADDR_WIDTH-1:0]             wb_line_addr_in,
    output reg                               wb_word_write_en,
    output reg  [WORD_INDEX_WIDTH-1:0]       wb_word_write_index,
    output reg  [31:0]                       wb_word_write_data,
    output reg                               wb_commit_line,
    output reg                               wb_consume_line,
    input  wire                              wb_line_valid,
    input  wire [ADDR_WIDTH-1:0]             wb_line_addr_out,
    input  wire [LINE_WIDTH-1:0]             wb_line_data_out
);
```

The controller uses one-hot way signals throughout. It must treat
`compare_hit_multiple` as a fatal internal invariant failure.

## 6. SECDED Codeword Convention

The code uses even parity. Hamming positions are one-based; Verilog vectors
are zero-based.

| Hamming position | Verilog bit | Purpose |
|---:|---:|---|
| 1 | 0 | Hamming parity |
| 2 | 1 | Hamming parity |
| 4 | 3 | Hamming parity |
| 8 | 7 | Hamming parity |
| 16 | 15 | Hamming parity |
| 32 | 31 | Hamming parity |
| 3, 5-7, 9-15, 17-31, 33-38 | Corresponding position minus 1 | Data |
| N/A | 38 | Overall parity |

Data bits are placed in increasing order: `data_in[0]` occupies the lowest
available non-parity Hamming position and `data_in[31]` occupies the highest.

Each Hamming parity bit covers positions whose binary position number contains
the parity position's bit. The parity bit is included in its own parity group.
The XOR of every complete parity group is zero for an uncorrupted codeword.

The overall parity bit makes the XOR reduction of `codeword[38:0]` zero.

Decoder classification:

| Syndrome | Overall mismatch | Classification |
|---|---:|---|
| 0 | 0 | No error |
| Nonzero | 1 | Correct the Hamming position indicated by syndrome |
| 0 | 1 | Correct overall parity bit 38 |
| Nonzero | 0 | Detected double-bit error; do not correct |

`correctable_error` is asserted for either single-bit case, including an error
in the overall parity bit.

## 7. Pseudo-LRU Convention

The state bit value identifies the subtree or way that should be evicted next.

### 7.1 Direct-mapped

There is no pseudo-LRU state. `victim_way` is always `1'b1`.

### 7.2 Two-way

One bit is stored per set:

```text
0 -> way 0 is LRU
1 -> way 1 is LRU
```

Updates:

```text
access way 0 -> state = 1
access way 1 -> state = 0
```

### 7.3 Four-way

Three bits are stored per set:

```text
state[0] -> root: ways 0/1 versus ways 2/3
state[1] -> left subtree: way 0 versus way 1
state[2] -> right subtree: way 2 versus way 3
```

Each bit identifies the LRU direction:

```text
state[0] = 0 -> select left subtree
state[0] = 1 -> select right subtree
state[1] = 0 -> select way 0
state[1] = 1 -> select way 1
state[2] = 0 -> select way 2
state[2] = 1 -> select way 3
```

Updates:

| Accessed way | New root | New child bit |
|---:|---:|---|
| 0 | 1 | `state[1] = 1` |
| 1 | 1 | `state[1] = 0` |
| 2 | 0 | `state[2] = 1` |
| 3 | 0 | `state[2] = 0` |

The unvisited child bit is unchanged. Invalid-way selection overrides this
state, choosing the lowest-numbered invalid way.

## 8. Clock and Reset Behavior

Reset is sampled synchronously:

```verilog
always @(posedge clk) begin
    if (!reset_n) begin
        // reset state
    end else begin
        // normal state update
    end
end
```

Reset clears:

- Controller state and request/response validity
- Tag valid and dirty bits
- Pseudo-LRU state
- Writeback-buffer validity
- Error accumulation registers

Reset does not clear:

- Tag bits
- Tag parity storage
- Data storage
- Writeback-buffer data bits

Invalid state prevents uninitialized storage from affecting behavior.

## 9. Read and Write Timing Examples

Cycle names describe rising-edge intervals, not fixed performance guarantees.
Controller implementation may add a state but may not violate handshakes.

### 9.1 Read hit without error

| Cycle | Event |
|---:|---|
| 0 | `req_valid && req_ready`; request is captured |
| 1 | Controller issues synchronous tag lookup |
| 2 | Tag results are evaluated; selected data read is issued |
| 3 | Stored word is decoded |
| 4 | `resp_valid` is asserted with read data |
| 5+ | Response remains stable until `resp_ready` |

### 9.2 Write hit

| Cycle | Event |
|---:|---|
| 0 | Request is captured |
| 1 | Controller issues synchronous tag lookup |
| 2 | Hit is evaluated; new word is encoded and written |
| 3 | Metadata dirty bit and pseudo-LRU state are updated |
| 4 | Write completion response is asserted |

### 9.3 Read miss with clean victim

| Phase | Event |
|---|---|
| Lookup | Request misses and victim is selected |
| Refill request | Line-aligned memory read is accepted |
| Refill wait | Controller waits with one transaction outstanding |
| Install | Eight words are encoded and written one per cycle |
| Replay | Original request runs through normal lookup/read path |
| Response | Requested word is returned |

### 9.4 Miss with dirty victim

The controller reads and decodes all eight victim words, one per cycle, into
the writeback buffer. It aborts on an uncorrectable word. Otherwise it commits
the buffer, waits for a successful write acknowledgement, then requests the
refill. The victim is never overwritten before the writeback acknowledgement.

## 10. `ECC_ENABLE=0` Behavior

When `ECC_ENABLE=0`:

- `STORED_WORD_WIDTH` is 32.
- Refill and processor-write data are stored without encoding.
- Read data bypasses the decoder.
- Dirty writeback data bypasses ECC checking.
- `resp_correctable_err` and `resp_uncorrectable_err` remain zero.
- ECC correction/rewrite states are skipped.
- Hamming modules may remain structurally instantiated, but their outputs are
  unselected and should be removed by synthesis.
- Tag parity behavior is unchanged and controlled independently by
  `TAG_PARITY_ENABLE`.

The controller's external protocol and cache hit/miss behavior remain identical
between ECC-enabled and ECC-disabled configurations.

## 11. Testbench Contract

Every test top must:

- Accept `+SEED=<integer>` and print the selected seed.
- Accept `+VCD=<path>` and write the waveform to that path.
- Include a finite timeout that calls `$fatal`.
- Call `$fatal` immediately on a failed check.
- Print `TEST_PASS` before successful `$finish`.
- Avoid classes, UVM, covergroups, and unsupported concurrent SVA.
- Return a nonzero `vvp` status on failure through `$fatal`.

