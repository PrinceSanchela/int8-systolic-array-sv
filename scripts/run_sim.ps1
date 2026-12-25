<#
.SYNOPSIS
    One-command build & verification runner for MTIA-Lite Systolic Array on Windows.
.PARAMETER N
    Systolic array dimension (default: 4).
.PARAMETER Seed
    Random seed for Python golden model vector generation (default: 42).
.PARAMETER Wave
    Launch GTKWave after simulation completes.
#>
param(
    [int]$N = 4,
    [int]$Seed = 42,
    [switch]$Wave
)

$ErrorActionPreference = "Stop"

New-Item -ItemType Directory -Force -Path "sim" | Out-Null

Write-Host "[1/5] Generating bit-exact golden vectors (N=$N, seed=$Seed)..." -ForegroundColor Cyan
python scripts/golden_model.py --n $N --seed $Seed --out sim/vectors
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "[2/5] Running unit test: mac_pe..." -ForegroundColor Cyan
iverilog -g2012 -Wall -o sim/tb_mac_pe.vvp rtl/mac_pe.sv tb/tb_mac_pe.sv
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
vvp sim/tb_mac_pe.vvp
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "[3/5] Running unit test: sync_fifo..." -ForegroundColor Cyan
iverilog -g2012 -Wall -o sim/tb_sync_fifo.vvp rtl/sync_fifo.sv tb/tb_sync_fifo.sv
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
vvp sim/tb_sync_fifo.vvp
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "[4/5] Running unit test: post_process_unit..." -ForegroundColor Cyan
iverilog -g2012 -Wall -o sim/tb_post_process.vvp rtl/post_process_unit.sv tb/tb_post_process.sv
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
vvp sim/tb_post_process.vvp
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "[5/5] Running full-system self-checking test: systolic_accel_top..." -ForegroundColor Cyan
$rtl = @(
    "rtl/mac_pe.sv",
    "rtl/input_skew_buffer.sv",
    "rtl/output_deskew_buffer.sv",
    "rtl/sync_fifo.sv",
    "rtl/post_process_unit.sv",
    "rtl/systolic_array.sv",
    "rtl/accel_controller.sv",
    "rtl/systolic_accel_top.sv"
)
iverilog -g2012 -Wall "-Ptb_systolic_accel.N=$N" -o sim/tb_systolic_accel.vvp @rtl tb/tb_systolic_accel.sv
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
vvp sim/tb_systolic_accel.vvp
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "`nALL SIMULATIONS PASSED SUCCESSFULLY!" -ForegroundColor Green

if ($Wave -and (Get-Command gtkwave -ErrorAction SilentlyContinue)) {
    Start-Process gtkwave -ArgumentList "sim/systolic_accel.vcd"
}
