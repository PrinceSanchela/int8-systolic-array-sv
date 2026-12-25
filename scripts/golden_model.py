#!/usr/bin/env python3
"""
Bit-exact golden reference model & test-vector generator for the
MTIA-Lite Parameterized INT8 Weight-Stationary Systolic Array Accelerator.

Generates hex stimulus/expected-output files under `sim/vectors/` for:
  1. identity   - Identity weight matrix sanity check
  2. corner     - Extreme INT8 values (-128, +127, 0) for saturation & sign-ext
  3. rand_raw   - Randomized matrix multiply (no bias, no ReLU, shift=0)
  4. rand_fused - Randomized GEMM + Bias + ReLU + Round-Half-Up + INT8 Saturation
  5. tall_gemm  - Rectangular M x N matrix (M=12 > N) with streaming bubbles/backpressure

Usage:
    python scripts/golden_model.py --n 4 --out sim/vectors
"""

from __future__ import annotations

import argparse
import os
import random
from typing import List, Tuple

INT8_MIN = -128
INT8_MAX = 127
INT32_MIN = -(1 << 31)
INT32_MAX = (1 << 31) - 1


def clamp_s32(val: int) -> int:
    """Wrap to 32-bit two's complement signed integer."""
    val &= 0xFFFFFFFF
    if val >= 0x80000000:
        val -= 0x100000000
    return val


def to_hex(val: int, bits: int) -> str:
    mask = (1 << bits) - 1
    return f"{val & mask:0{bits // 4}x}"


def pack_row(row: List[int], elem_bits: int) -> str:
    """Pack row[0] into LSBs, row[N-1] into MSBs (matches Verilog packed vectors)."""
    parts = [to_hex(v, elem_bits) for v in reversed(row)]
    return "".join(parts)


def post_process(
    acc: int, bias: int, bias_en: int, relu_en: int, shift_amt: int
) -> Tuple[int, int]:
    """Bit-exact match of rtl/post_process_unit.sv."""
    biased = clamp_s32(acc + bias) if bias_en else clamp_s32(acc)
    activated = 0 if (relu_en and biased < 0) else biased
    if shift_amt != 0:
        rounded = clamp_s32(activated + (1 << (shift_amt - 1)))
        shifted = rounded >> shift_amt
    else:
        shifted = activated
    quant = max(INT8_MIN, min(INT8_MAX, shifted))
    return activated, quant


def gemm_golden(
    A: List[List[int]],
    W: List[List[int]],
    bias: List[int],
    bias_en: int,
    relu_en: int,
    shift_amt: int,
) -> Tuple[List[List[int]], List[List[int]]]:
    M = len(A)
    N = len(W)
    out_acc: List[List[int]] = []
    out_quant: List[List[int]] = []
    for m in range(M):
        acc_row = []
        q_row = []
        for j in range(N):
            s = 0
            for k in range(N):
                s = clamp_s32(s + A[m][k] * W[k][j])
            acc_val, q_val = post_process(s, bias[j], bias_en, relu_en, shift_amt)
            acc_row.append(acc_val)
            q_row.append(q_val)
        out_acc.append(acc_row)
        out_quant.append(q_row)
    return out_acc, out_quant


def write_case(
    out_dir: str,
    name: str,
    A: List[List[int]],
    W: List[List[int]],
    bias: List[int],
    bias_en: int,
    relu_en: int,
    shift_amt: int,
) -> None:
    N = len(W)
    M = len(A)
    out_acc, out_quant = gemm_golden(A, W, bias, bias_en, relu_en, shift_amt)

    case_dir = os.path.join(out_dir, name)
    os.makedirs(case_dir, exist_ok=True)

    with open(os.path.join(case_dir, "meta.txt"), "w", encoding="utf-8") as f:
        f.write(f"{M} {N} {bias_en} {relu_en} {shift_amt}\n")

    with open(os.path.join(case_dir, "weights.hex"), "w", encoding="utf-8") as f:
        # Weight-stationary loader expects bottom row W[N-1] first -> top row W[0] last
        for k in range(N - 1, -1, -1):
            f.write(pack_row(W[k], 8) + "\n")

    with open(os.path.join(case_dir, "activations.hex"), "w", encoding="utf-8") as f:
        for m in range(M):
            f.write(pack_row(A[m], 8) + "\n")

    with open(os.path.join(case_dir, "bias.hex"), "w", encoding="utf-8") as f:
        f.write(pack_row(bias, 32) + "\n")

    with open(os.path.join(case_dir, "expected_acc.hex"), "w", encoding="utf-8") as f:
        for m in range(M):
            f.write(pack_row(out_acc[m], 32) + "\n")

    with open(os.path.join(case_dir, "expected_quant.hex"), "w", encoding="utf-8") as f:
        for m in range(M):
            f.write(pack_row(out_quant[m], 8) + "\n")


def main() -> None:
    parser = argparse.ArgumentParser(description="Generate INT8 systolic array test vectors")
    parser.add_argument("--n", type=int, default=4, help="Systolic array dimension N (default: 4)")
    parser.add_argument("--seed", type=int, default=42, help="Random seed")
    parser.add_argument("--out", type=str, default="sim/vectors", help="Output directory")
    args = parser.parse_args()

    N = args.n
    rng = random.Random(args.seed)
    os.makedirs(args.out, exist_ok=True)

    # 1. Identity test
    W_id = [[1 if i == j else 0 for j in range(N)] for i in range(N)]
    A_id = [[(i * N + j + 1) % 100 - 50 for j in range(N)] for i in range(N)]
    write_case(args.out, "identity", A_id, W_id, [0] * N, 0, 0, 0)

    # 2. Corner-case extreme signed values
    W_cor = [[INT8_MIN if (i + j) % 2 == 0 else INT8_MAX for j in range(N)] for i in range(N)]
    A_cor = [
        [INT8_MIN] * N,
        [INT8_MAX] * N,
        [INT8_MIN if j % 2 == 0 else INT8_MAX for j in range(N)],
        [0] * N,
    ]
    write_case(args.out, "corner", A_cor, W_cor, [500] * N, 1, 0, 6)

    # 3. Random raw GEMM
    W_r1 = [[rng.randint(INT8_MIN, INT8_MAX) for _ in range(N)] for _ in range(N)]
    A_r1 = [[rng.randint(INT8_MIN, INT8_MAX) for _ in range(N)] for _ in range(8)]
    write_case(args.out, "rand_raw", A_r1, W_r1, [0] * N, 0, 0, 0)

    # 4. Random fused GEMM + Bias + ReLU + Round + Saturate
    W_r2 = [[rng.randint(INT8_MIN, INT8_MAX) for _ in range(N)] for _ in range(N)]
    A_r2 = [[rng.randint(INT8_MIN, INT8_MAX) for _ in range(N)] for _ in range(8)]
    bias_r2 = [rng.randint(-1000, 1000) for _ in range(N)]
    write_case(args.out, "rand_fused", A_r2, W_r2, bias_r2, 1, 1, 7)

    # 5. Tall rectangular GEMM (M=12) for throughput & streaming stress
    W_tall = [[rng.randint(-64, 63) for _ in range(N)] for _ in range(N)]
    A_tall = [[rng.randint(-64, 63) for _ in range(N)] for _ in range(12)]
    bias_tall = [rng.randint(-200, 200) for _ in range(N)]
    write_case(args.out, "tall_gemm", A_tall, W_tall, bias_tall, 1, 1, 5)

    print(f"[golden_model] Generated 5 test suites (N={N}, seed={args.seed}) in {args.out}")


if __name__ == "__main__":
    main()
