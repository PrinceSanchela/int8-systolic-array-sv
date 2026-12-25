# Parameterized INT8 Weight-Stationary Systolic Array

[![RTL CI](https://img.shields.io/badge/RTL%20CI-Icarus%20Verilog%20%7C%20Verilator-blue)](#continuous-integration)
[![Language](https://img.shields.io/badge/HDL-SystemVerilog%20(IEEE%201800--2012)-orange)](rtl/)
[![License](https://img.shields.io/badge/License-MIT-green)](LICENSE)

A synthesizable, parameterized **INT8 Weight-Stationary Systolic Array** accelerator written in SystemVerilog—built as part of my VLSI / ASIC design portfolio at SVNIT Surat.

Designed as a clean, industry-grade ASIC RTL & verification repository featuring:
- **Fully parameterized `N x N` 2D MAC mesh** (`DATA_W = 8`, `ACC_W = 32` default)
- **Diagonal wavefront input skew & output deskew buffers**
- **Fused single-cycle post-processing epilogue** (Bias Add + ReLU + Round-Half-Up Shift + INT8 Saturation)
- **Elastic FWFT output FIFO** providing strict AXI-Stream `valid`/`ready` backpressure compliance
- **Hardware performance counters** (`perf_total_cycles`, `perf_active_cycles`)
- **Bit-exact Python golden reference model** & randomized vector generator
- **Self-checking SystemVerilog unit & full-system testbenches** with protocol assertions and VCD waveform output
- **GitHub Actions CI** running Icarus Verilog (`-g2012 -Wall`) + Verilator static lint + Yosys synthesis script

---

## Architecture Overview

```mermaid
flowchart LR
    W["Weight Stream<br/>(w_valid / w_ready)"] --> SA
    A["Activation Stream<br/>(act_valid / act_ready)"] --> SK["Input Skew Buffer<br/>(row r delayed r cycles)"]
    SK --> SA["N x N Weight-Stationary<br/>Systolic Array<br/>(INT8 x INT8 -> INT32)"]
    SA --> DK["Output Deskew Buffer<br/>(col c delayed N-1-c cycles)"]
    DK --> PP["Fused Post-Process Unit<br/>(Bias + ReLU + Shift + INT8 Sat)"]
    PP --> FIFO["Elastic FWFT Output FIFO<br/>(Depth 16)"]
    FIFO --> OUT["Output Stream<br/>(out_valid / out_ready)"]
    CTRL["accel_controller FSM<br/>(IDLE / LOAD / COMPUTE / DRAIN / DONE)"] -.-> SA
    CTRL -.-> SK
    CTRL -.-> DK
    CTRL -.-> PP
    CTRL -.-> FIFO
```

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for the complete cycle-by-cycle timing proof, FSM diagram, module hierarchy, and scaling analysis (`4x4` through `32x32`).

---

## Repository Structure

```text
├── .github/workflows/ci.yml      # GitHub Actions: Icarus Verilog sim + Verilator lint
├── docs/ARCHITECTURE.md          # Microarchitecture spec, timing proofs, PPA scaling
├── rtl/
│   ├── mac_pe.sv                 # Weight-stationary signed INT8×INT8→INT32 MAC PE
│   ├── input_skew_buffer.sv      # Diagonal wavefront input alignment buffer
│   ├── output_deskew_buffer.sv   # Column output deskew buffer
│   ├── sync_fifo.sv              # Parameterized FWFT synchronous FIFO
│   ├── post_process_unit.sv      # Bias + ReLU + Round-Half-Up + INT8 saturation
│   ├── systolic_array.sv         # Parameterized N×N 2D PE mesh
│   ├── accel_controller.sv       # 5-state execution & pipeline drain FSM
│   └── systolic_accel_top.sv     # Top-level accelerator wrapper & perf counters
├── tb/
│   ├── tb_mac_pe.sv              # Directed + randomized MAC PE unit test (205 checks)
│   ├── tb_sync_fifo.sv           # Wrap-around, overflow, sim R+W stress test (166 checks)
│   ├── tb_post_process.sv        # Rounding, ReLU & saturation unit test (8 checks)
│   └── tb_systolic_accel.sv      # Full-system golden-vector testbench + protocol checks
├── scripts/
│   ├── golden_model.py           # Bit-exact Python GEMM + requantization generator
│   ├── run_sim.ps1               # One-command Windows PowerShell test runner
│   └── synth_yosys.ys            # Generic ASIC synthesis & stat check script (Yosys)
├── Makefile                      # Cross-platform Linux/macOS/CI build system
├── LICENSE                       # MIT License
└── README.md
```

---

## Verified Simulation Results (`N = 4`)

All unit and full-system self-checking testbenches pass with **zero failures** and **zero AXI-Stream protocol violations** under `iverilog -g2012 -Wall`:

| Test Suite | Scope | Result | Cycles | Active | Throughput | Utilization |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: |
| `tb_mac_pe` | Directed corners + 200 random INT8 MACs | **PASS (205/205)** | — | — | — | — |
| `tb_sync_fifo` | Full/empty, overflow guard, sim R+W, 300 random ops | **PASS (166/166)** | — | — | — | — |
| `tb_post_process` | Bias, ReLU, round-half-up shift, ±128/+127 clamp | **PASS (8/8)** | — | — | — | — |
| `identity` | `M=4, N=4` identity weight matrix | **PASS** | 13 | 12 | 4.92 MAC/cyc | 92.3% |
| `corner` | `M=4, N=4` extreme `-128/+127`, bias, shift=6 | **PASS** | 13 | 12 | 4.92 MAC/cyc | 92.3% |
| `rand_raw` | `M=8, N=4` random INT8 GEMM → INT32 | **PASS** | 17 | 16 | 7.53 MAC/cyc | 94.1% |
| `rand_fused` | `M=8, N=4` fused GEMM + bias + ReLU + shift=7 | **PASS** | 17 | 16 | 7.53 MAC/cyc | 94.1% |
| `tall_gemm` | `M=12, N=4` streaming bubbles + backpressure | **PASS** | 26 | 20 | 7.38 MAC/cyc | 76.9% |

**Full-System Summary (`N = 4`):** `PASS=36 rows | FAIL=0 rows | PROTO_ERR=0`

### Parameterized Scaling Verification (`N = 8`, 64 MAC PEs)

Verified with zero RTL edits via `scripts/run_sim.ps1 -N 8` (or `make N=8 sys`):

| Test Suite | Config | Result | Cycles | Active | Throughput | Utilization |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: |
| `identity` | `M=8, N=8` | **PASS** | 25 | 24 | 20.48 MAC/cyc | 96.0% |
| `corner` | `M=4, N=8` | **PASS** | 21 | 20 | 12.19 MAC/cyc | 95.2% |
| `rand_raw` | `M=8, N=8` | **PASS** | 25 | 24 | 20.48 MAC/cyc | 96.0% |
| `rand_fused` | `M=8, N=8` | **PASS** | 25 | 24 | 20.48 MAC/cyc | 96.0% |
| `tall_gemm` | `M=12, N=8` (stress=1) | **PASS** | 34 | 28 | 22.59 MAC/cyc | 82.4% |

**Full-System Summary (`N = 8`):** `PASS=40 rows | FAIL=0 rows | PROTO_ERR=0`

---

## Quick Start

### Windows (PowerShell + Icarus Verilog)
```powershell
powershell -ExecutionPolicy Bypass -File scripts/run_sim.ps1
```
To open the generated waveform (`sim/systolic_accel.vcd`) in GTKWave automatically:
```powershell
powershell -ExecutionPolicy Bypass -File scripts/run_sim.ps1 -Wave
```

### Linux / macOS (Make)
```bash
make sim            # Generate vectors & run all unit + full-system tests
make N=8 vectors    # Generate vectors for an 8x8 configuration
make lint           # Run Verilator static lint (-Wall)
make synth          # Run Yosys generic ASIC synthesis & gate/FF stats
make clean          # Remove compiled simulation artifacts
```

---

## Key ASIC Design Highlights

- **Strict Valid/Ready Compliance:** Integrating a First-Word Fall-Through (FWFT) `sync_fifo` at the output decouples the systolic pipeline from downstream stalls, ensuring `out_valid` never depends combinationally on `out_ready`.
- **Exact Bubble Handling:** `valid_pipe` shifts strictly under `array_en`, guaranteeing zero dropped or duplicated output rows during arbitrary upstream starvation or downstream backpressure.
- **Clean Synthesis Discipline:** Uses synchronous active-low resets (`rst_n`), packed 1D port vectors for maximum EDA portability, zero latches, and explicit sign extension on the `INT8 x INT8 -> INT32` datapath.
- **Hardware/Software Co-Verification:** Python golden model matches RTL bit-for-bit across two's-complement wrapping, round-half-up arithmetic right shifts, and signed saturation.

---

## License

Released under the [MIT License](LICENSE).
