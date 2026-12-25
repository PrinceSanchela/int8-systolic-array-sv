# Waveform Inspection Guide (GTKWave)

Run the simulation and launch GTKWave on the generated VCD:

```powershell
# Windows (PowerShell)
powershell -ExecutionPolicy Bypass -File scripts/run_sim.ps1 -Wave
```

```bash
# Linux / macOS
make sim
gtkwave sim/systolic_accel.vcd
```

## Recommended Signals to Trace

1. **Control & Handshake (`tb_systolic_accel.dut`)**
   - `clk`, `rst_n`
   - `u_ctrl.state_dbg[2:0]` (`0=IDLE`, `1=LOAD_WEIGHTS`, `2=COMPUTE`, `3=DRAIN`, `4=DONE`)
   - `start_load`, `w_valid`, `w_ready`
   - `start_compute`, `act_valid`, `act_ready`
   - `out_valid`, `out_ready`
   - `busy`, `done`

2. **Systolic Wavefront Alignment (`dut.u_skew`, `dut.u_deskew`)**
   - `act_data` vs. `act_skewed` — observe row `r` staggered by `r` clock cycles.
   - `psum_raw` vs. `psum_deskewed` — observe column `c` realigned so all `N` elements of each output row emerge simultaneously.

3. **Elastic Output FIFO & Backpressure (`dut`)**
   - `array_en`, `valid_pipe`, `pp_valid_out[0]`
   - `out_fifo_wr_en`, `out_fifo_rd_en`, `out_fifo_full`, `out_fifo_empty`
   - During the `tall_gemm` stress test, verify `out_valid` remains high whenever `out_ready` drops low.

4. **Hardware Performance Counters (`dut`)**
   - `perf_total_cycles`
   - `perf_active_cycles`
