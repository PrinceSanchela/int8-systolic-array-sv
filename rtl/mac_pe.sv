// =============================================================================
// Module:  mac_pe
// Project: MTIA-Lite Systolic Array AI Accelerator
// Author:  ASIC Portfolio Project
// Description:
//   Weight-Stationary Multiply-Accumulate (MAC) Processing Element (PE).
//   Supports two operating phases:
//     1) Weight load (load_weight=1): shifts signed weight vertically top->bottom.
//     2) Compute (en=1): forwards activation left->right and computes
//        psum_out <= psum_in + (act_in * weight_reg) with full signed precision.
// =============================================================================
`timescale 1ns / 1ps

module mac_pe #(
    parameter int DATA_W = 8,
    parameter int ACC_W  = 32
) (
    input  logic                     clk,
    input  logic                     rst_n,
    input  logic                     en,
    input  logic                     load_weight,
    input  logic signed [DATA_W-1:0] w_in,
    input  logic signed [DATA_W-1:0] act_in,
    input  logic signed [ACC_W-1:0]  psum_in,
    output logic signed [DATA_W-1:0] w_out,
    output logic signed [DATA_W-1:0] act_out,
    output logic signed [ACC_W-1:0]  psum_out
);

    logic signed [DATA_W-1:0] weight_reg;
    logic signed [2*DATA_W-1:0] prod;
    logic signed [ACC_W-1:0]    prod_ext;

    // Sign-extended multiplication to accumulator width
    assign prod     = act_in * weight_reg;
    assign prod_ext = {{(ACC_W - 2*DATA_W){prod[2*DATA_W-1]}}, prod};

    // Weight daisy-chain output
    assign w_out = weight_reg;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            weight_reg <= '0;
            act_out    <= '0;
            psum_out   <= '0;
        end else begin
            if (load_weight) begin
                weight_reg <= w_in;
            end
            if (en) begin
                act_out  <= act_in;
                psum_out <= psum_in + prod_ext;
            end
        end
    end

endmodule
