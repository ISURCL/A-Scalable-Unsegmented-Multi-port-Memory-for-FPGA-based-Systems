# A Scalable Unsegmented Multi-port Memory for FPGA-based Systems

[![CI](../../actions/workflows/ci.yml/badge.svg)](../../actions/workflows/ci.yml)
[![License](https://img.shields.io/badge/License-Apache%202.0-blue.svg)](LICENSE)

Self-contained, synthesizable SystemVerilog (IEEE 1800) implementations of the two banked, unsegmented multi-port memory architectures presented in [*"A Scalable Unsegmented Multi-port Memory for FPGA-based Systems"*](./docs/paper/A_Scalable_Unsegmented_Multi-port_Memory_for_FPGA-based_Systems.pdf) (Reconfigurable Computing Laboratory, Iowa State University):

1. **Omega Multi-port Memory** (`rtl/omega_multi_port_memory.sv`) — uses per-port Linked List FIFOs and pipelined Omega multistage interconnect networks (`O(N log N)` logic scaling; scales up to 256 ports / 1 MB on Virtex-7 V2000T).
2. **Fully-connected Multi-port Memory** (`rtl/fully_connected_multi_port_memory.sv`) — uses fully-connected crossbar networks with round-robin arbiters (`O(N^2)` logic scaling; higher throughput under uneven traffic and lower latency for smaller port counts, recommended below 16 ports).

Both cores share an identical top-level SystemVerilog interface with 2D packed port arrays, expose a flat unsegmented address space via low-bit bank interleaving, buffer requests to resolve bank contention, and reorder read responses per port so reads return strictly in issue order.

---

## Architecture Comparison

| Property | Omega Multi-port Memory (`omega_multi_port_memory`) | Fully-connected Multi-port Memory (`fully_connected_multi_port_memory`) |
| --- | --- | --- |
| **Buffering** | `N` per-port `linked_list_fifo` blocks (`N` colors) | `N^2` `std_fifo` lanes inside two `cross_bar` networks |
| **Routing Network** | Two pipelined `omega_network_ff` networks (`log2(N)` switch stages) | Two `cross_bar` networks (`N` independent `N:1` round-robin `arbiter`s) |
| **Resource Scaling** | `~O(N log N)` LUTs/FFs | `~O(N^2)` LUTs/FFs |
| **Max Ports (Virtex-7 V2000T)** | 256 ports | 64 ports |
| **Segregated Access Throughput** | `~1/N` (periodic Omega schedule) | `~100%` (independent arbiters) |
| **Recommended Use** | `>= 16` ports or area-constrained designs | `< 16` ports or lowest-latency / uneven traffic |

---

## Quickstart

### Prerequisites

- **Simulation & Linting**: [Verilator](https://www.veripool.org/verilator/) (`>= 5.0`)
- **Open-source elaboration/synthesis check**: [Yosys](https://yosyshq.net/yosys/)
- **FPGA synthesis (optional)**: Xilinx Vivado

### Common Commands

```bash
# Lint all RTL modules with Verilator (-Wall)
make lint

# Run unit testbenches for all building blocks
make unit

# Run self-checking functional tests for both memory architectures
make test

# Sweep port counts, data widths (including WIDTH=8), and buffer depths
make test-matrix

# Run the paper's 4 evaluation workloads (sequential, random, congested, segregated)
make bench PORTS=4 REORDER_DEPTH=64 FIFO_DEPTH=64

# Verify elaboration and synthesis with Yosys
make synth-yosys

# Out-of-context Xilinx Vivado synthesis (defaults to xc7a200tfbg676-2; pass PART=xc7v2000tflg1925-2 for Virtex-7)
make synth-vivado TOP=omega_multi_port_memory PORTS=8
make synth-vivado TOP=fully_connected_multi_port_memory PORTS=8

# Build the paper PDF from LaTeX sources in docs/paper/ (requires pdflatex + bibtex)
make paper
```

---

## Repository Layout

```text
.
├── rtl/                                      # Self-contained synthesizable SystemVerilog cores
│   ├── omega_multi_port_memory.sv            # Omega-network multi-port memory top-level
│   ├── fully_connected_multi_port_memory.sv  # Crossbar-based multi-port memory top-level
│   ├── linked_list_fifo.sv                   # Shared-RAM multi-color FIFO (with synchronous reset FSM)
│   ├── omega_network_ff.sv                   # Pipelined Omega multistage interconnect network
│   ├── basic_switch_ff.sv                    # 2-cycle pipelined 2x2 Banyan switch
│   ├── cross_bar.sv                          # N-to-N crossbar built from N arbiters
│   ├── arbiter.sv                            # N-to-1 round-robin arbiter with per-lane std_fifo
│   ├── std_fifo.sv                           # Synchronous circular FIFO
│   ├── reorder_queue.sv                      # Per-port read-response reordering buffer
│   └── simple_ram.sv                         # Synchronous single-port block RAM model
├── tb/
│   ├── multi_port_memory_tb.sv               # Self-checking functional test suite (both cores)
│   ├── multi_port_memory_bench.sv            # Paper benchmark suite (throughput & drain latency)
│   ├── multi_port_memory_gold.sv             # Reference behavioral multi-port memory model
│   └── unit/                                 # Unit tests for every RTL submodule
├── synth/
│   ├── vivado.tcl                            # Parameterized out-of-context Vivado synthesis
│   ├── constraints.xdc                       # 250 MHz (4.0 ns) clock constraint
│   └── yosys.ys                              # Yosys elaboration & assertion check
├── docs/                                     # Architecture diagrams, scaling plots, and paper sources
│   └── paper/                                # LaTeX sources, TikZ figures, Makefile, and built PDF
├── .github/workflows/ci.yml                  # Automated lint, unit, matrix, and Yosys CI
└── Makefile
```

---

## Architecture Overview

### Address Interleaving

Both memories expose a single flat address space of `DEPTH = FRAGMENT_DEPTH * PORTS` words. The lowest `$clog2(PORTS)` address bits select the destination memory bank (`0 .. PORTS-1`), and the upper bits index inside that bank (`0 .. FRAGMENT_DEPTH-1`). This interleaving distributes sequential accesses evenly across banks to avoid single-bank hotspots.

![Interleaving Addressing](./docs/interleaving_addressing.png)

### Omega Multi-port Memory (`omega_multi_port_memory`)

Incoming requests are buffered per port inside a `linked_list_fifo` indexed by destination bank (`color`). Every clock cycle, a synchronized counter advances the `omega_network_ff` switch configuration (`i ^ counter`), draining one matching bank color from each port without output conflicts. Read responses return through a mirror `omega_network_ff` using a delayed copy of the same control bits and are reordered per port by `reorder_queue`.

![Omega Multi-port Memory](./docs/omega_memory.png)

<details>
<summary>Building block details: Omega Network, Linked List FIFO, and Reorder Queue</summary>

#### Omega Network (`omega_network_ff` + `basic_switch_ff`)

Columns of 2-cycle pipelined Banyan switches route all `N` ports simultaneously with `log2(N)` stages. Flipping a column ON/OFF XORs the corresponding address bit, making the forward and return routes symmetric.

![Omega Network](./docs/omega_network.png)

#### Linked List FIFO (`linked_list_fifo`)

Maintains `PORTS` logical FIFOs ("colors") inside a single shared RAM block alongside a free-list pointer RAM. Each color reserves one empty tail slot, so usable capacity is `FIFO_DEPTH - PORTS` items (requiring `FIFO_DEPTH > PORTS`).

| Initial | Cycle 1 (push) | Cycle 2 (pop) | Cycle 3 (push + pop) |
| :---: | :---: | :---: | :---: |
| ![Initial](./docs/linked_list_fifo_1.png) | ![Cycle 1](./docs/linked_list_fifo_2.png) | ![Cycle 2](./docs/linked_list_fifo_3.png) | ![Cycle 3](./docs/linked_list_fifo_4.png) |

#### Reorder Queue (`reorder_queue`)

Because requests routed to different banks experience different queuing delays, read responses can return out of order. Each read is tagged with a sequential `index_tag` upon issue; `reorder_queue` stores returning data at its tag slot, tracks arrival in a 1-bit occupancy array, and releases responses strictly in issue order.

![Reorder Queue](./docs/reorder_queue.png)

</details>

### Fully-connected Multi-port Memory (`fully_connected_multi_port_memory`)

Requests enter `send_cross_bar`, which contains `PORTS` independent `PORTS`-to-1 round-robin `arbiter`s (one per memory bank), each buffering incoming lanes in `std_fifo`s. Read responses return through `recv_cross_bar` to the originating port's `reorder_queue`.

![Fully-connected Multi-port Memory](./docs/fully_connected_memory.png)

<details>
<summary>Crossbar interconnect structure</summary>

![Fully-connected Interconnect](./docs/crossbar.png)

</details>

---

## Interface & Integration Guide

Both `omega_multi_port_memory` and `fully_connected_multi_port_memory` share the exact same parameters (except `FIFO_DEPTH` default) and SystemVerilog port interface.

### Parameters

| Parameter | Default (`omega` / `fc`) | Constraints & Description |
| --- | --- | --- |
| `PORTS` | `8` | Number of memory ports/banks. **Must be a power of 2 (`>= 2`)**. |
| `WIDTH` | `64` | Data word width in bits (`>= 1`). |
| `FRAGMENT_DEPTH` | `512` | Words per single-port RAM bank. **Must be a power of 2 (`>= 2`)**. Total depth is `PORTS * FRAGMENT_DEPTH`. |
| `REORDER_DEPTH` | `32` | Maximum in-flight read requests per port. **Must be a power of 2 (`>= 4`)**. |
| `FIFO_DEPTH` | `REORDER_DEPTH` / `32` | Buffer depth per port/lane. **Must be a power of 2**. For `omega_multi_port_memory`, **must satisfy `FIFO_DEPTH > PORTS`** (e.g., `>= 2 * PORTS`). For `fully_connected_multi_port_memory`, must be `>= 8`. |

Derived local parameters:
- `DEPTH = FRAGMENT_DEPTH * PORTS`
- `ADDR_WIDTH = $clog2(DEPTH)`

### Ports (2D Packed Arrays)

Multi-port data and address buses use SystemVerilog 2D packed arrays so port `p` (`0 <= p < PORTS`) is indexed directly as `d[p]`, `q[p]`, and `addr[p]`.

| Port | Direction | Type | Description |
| --- | --- | --- | --- |
| `clk` | `input` | `logic` | Rising-edge system clock. |
| `rst` | `input` | `logic` | Active-high synchronous reset. Hold high for at least 2 clock cycles; `full` stays asserted while internal RAMs initialize. |
| `rd_en` | `input` | `logic [PORTS-1:0]` | Read request enable for port `p` (`rd_en[p]`). Must not be asserted when `full[p]` is high, or simultaneously with `wr_en[p]`. |
| `wr_en` | `input` | `logic [PORTS-1:0]` | Write request enable for port `p` (`wr_en[p]`). Must not be asserted when `full[p]` is high, or simultaneously with `rd_en[p]`. |
| `addr` | `input` | `logic [PORTS-1:0][ADDR_WIDTH-1:0]` | Address for port `p` (`addr[p]`). |
| `d` | `input` | `logic [PORTS-1:0][WIDTH-1:0]` | Write data for port `p` (`d[p]`). |
| `full` | `output` | `logic [PORTS-1:0]` | Backpressure indicator (`full[p]`). Asserted during reset initialization and whenever port `p` cannot accept a new request. |
| `stall` | `input` | `logic [PORTS-1:0]` | Downstream output backpressure (`stall[p]`). Asserting `stall[p]` pauses popping read responses from port `p`'s reorder queue. |
| `valid` | `output` | `logic [PORTS-1:0]` | Read response valid pulse (`valid[p]`), qualifying `q[p]`. |
| `q` | `output` | `logic [PORTS-1:0][WIDTH-1:0]` | Read response data for port `p` (`q[p]`). |

### Handshake & Semantics

- **Reset initialization**: After `rst` is deasserted, `reorder_queue` (and `linked_list_fifo` in the Omega core) sweep their internal pointer/occupancy RAMs (`~2 * max(REORDER_DEPTH, FIFO_DEPTH)` cycles). Wait until `full == '0` before issuing requests.
- **Per-port ordering**: Read responses on any single port `p` are guaranteed to return in strict issue order. Read-after-write (RAW) from the *same* port to the *same* address is preserved because requests to the same bank traverse the same FIFO/arbiter lane in order.
- **No cross-port memory coherence**: Because buffering and routing introduce variable multi-cycle latency across different ports/banks, simultaneous or back-to-back writes and reads across *different* ports to the same address are **not** ordered against each other. Applications requiring cross-port synchronization should drain/fence or partition addresses externally.

### Instantiation Example

```systemverilog
localparam int PORTS          = 8;
localparam int WIDTH          = 64;
localparam int FRAGMENT_DEPTH = 512;
localparam int REORDER_DEPTH  = 64;
localparam int FIFO_DEPTH     = 64;
localparam int ADDR_WIDTH     = $clog2(PORTS * FRAGMENT_DEPTH);

logic                             rst, clk;
logic [PORTS-1:0]                 rd_en, wr_en, stall, valid, full;
logic [PORTS-1:0][WIDTH-1:0]      d, q;
logic [PORTS-1:0][ADDR_WIDTH-1:0] addr;

omega_multi_port_memory #(
    .PORTS          (PORTS),
    .WIDTH          (WIDTH),
    .FRAGMENT_DEPTH (FRAGMENT_DEPTH),
    .REORDER_DEPTH  (REORDER_DEPTH),
    .FIFO_DEPTH     (FIFO_DEPTH)
) u_shared_mem (
    .rst   (rst),
    .clk   (clk),
    .rd_en (rd_en),
    .wr_en (wr_en),
    .d     (d),
    .q     (q),
    .addr  (addr),
    .stall (stall),
    .valid (valid),
    .full  (full)
);
```

---

## Paper Benchmark Results

The paper evaluates both memories across four read-access patterns (`sequential`, `random`, `congested`, `segregated`) on a Xilinx Virtex-7 V2000T (`WIDTH = 64`, `FRAGMENT_DEPTH = 512`). You can reproduce these workloads directly in simulation with `make bench`:

```bash
make bench PORTS=8 REORDER_DEPTH=64 FIFO_DEPTH=64
```

![Resource Utilization Scaling](./docs/port_resources.png)
![Random Access Throughput Scaling](./docs/port_throughput.png)

---

## Citation

If you use this work in research, please cite:

```bibtex
@inproceedings{townsend2015scalable,
  title     = {A Scalable Unsegmented Multi-port Memory for FPGA-based Systems},
  author    = {Townsend, Kevin R. and Attia, Osama G. and Jones, Phillip H. and Zambreno, Joseph},
  booktitle = {International Journal of Reconfigurable Computing (IJRC)},
  institution = {Iowa State University, Reconfigurable Computing Laboratory},
  year      = {2015}
}
```
