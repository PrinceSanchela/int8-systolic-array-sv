// =============================================================================
// Module:  post_process_unit
// Project: MTIA-Lite Systolic Array AI Accelerator
// Description:
//   Single-cycle registered post-processing pipeline per output lane:
//     1) Optional signed 32-bit bias addition
//     2) Optional ReLU activation (clamp negative values to 0)
//     3) Arithmetic right-shift requantization with round-half-up
//     4) Signed INT8 saturation to [-128, +127]
// =============================================================================
`timescale 1ns / 1ps

module post_process_unit #(
    parameter int ACC_W  = 32,
    parameter int DATA_W = 8
) (
    input  logic                     clk,
    input  logic                     rst_n,
    input  logic                     en,
    input  logic                     valid_in,
    input  logic                     bias_en,
    input  logic                     relu_en,
    input  logic [4:0]               shift_amt,
    input  logic signed [ACC_W-1:0]  acc_in,
    input  logic signed [ACC_W-1:0]  bias_in,
    output logic                     valid_out,
    output logic signed [ACC_W-1:0]  acc_out,
    output logic signed [DATA_W-1:0] quant_out
);

    localparam logic signed [ACC_W-1:0] Q_MAX =  (1 <<< (DATA_W - 1)) - 1; // +127 for INT8
    localparam logic signed [ACC_W-1:0] Q_MIN = -(1 <<< (DATA_W - 1));     // -128 for INT8

    logic signed [ACC_W-1:0] biased;
    logic signed [ACC_W-1:0] activated;
    logic signed [ACC_W-1:0] rounded;
    logic signed [ACC_W-1:0] shifted;
    logic signed [DATA_W-1:0] clamped;

    always_comb begin
        // 1. Bias addition
        biased = bias_en ? (acc_in + bias_in) : acc_in;

        // 2. ReLU activation
        if (relu_en && (biased < 0)) begin
            activated = '0;
        end else begin
            activated = biased;
        end

        // 3. Round-half-up & arithmetic right shift
        if (shift_amt != 5'd0) begin
            rounded = activated + (ACC_W'(1) <<< (shift_amt - 5'd1));
            shifted = rounded >>> shift_amt;
        end else begin
            rounded = activated;
            shifted = activated;
        end

        // 4. Signed saturation to DATA_W bits
        if (shifted > Q_MAX) begin
            clamped = Q_MAX[DATA_W-1:0];
        end else if (shifted < Q_MIN) begin
            clamped = Q_MIN[DATA_W-1:0];
        end else begin
            clamped = shifted[DATA_W-1:0];
        end
    end

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            valid_out <= 1'b0;
            acc_out   <= '0;
            quant_out <= '0;
        end else if (en) begin
            valid_out <= valid_in;
            acc_out   <= activated;
            quant_out <= clamped;
        end
    end

endmodule
