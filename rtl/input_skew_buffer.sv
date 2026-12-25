// =============================================================================
// Module:  input_skew_buffer
// Project: MTIA-Lite Systolic Array AI Accelerator
// Description:
//   Diagonal wavefront alignment buffer for systolic array activations.
//   Delays row r by r clock cycles (r = 0..N-1) so activations arrive at
//   PE(r, c) in lockstep with vertical partial sums.
// =============================================================================
`timescale 1ns / 1ps

module input_skew_buffer #(
    parameter int N      = 4,
    parameter int DATA_W = 8
) (
    input  logic                  clk,
    input  logic                  rst_n,
    input  logic                  en,
    input  logic [N*DATA_W-1:0]   in_vec,
    output logic [N*DATA_W-1:0]   out_vec
);

    genvar r, d;
    generate
        for (r = 0; r < N; r++) begin : gen_row
            if (r == 0) begin : gen_bypass
                assign out_vec[r*DATA_W +: DATA_W] = in_vec[r*DATA_W +: DATA_W];
            end else begin : gen_delay
                logic [DATA_W-1:0] shift_reg [0:r-1];

                always_ff @(posedge clk) begin
                    if (!rst_n) begin
                        for (int i = 0; i < r; i++) begin
                            shift_reg[i] <= '0;
                        end
                    end else if (en) begin
                        shift_reg[0] <= in_vec[r*DATA_W +: DATA_W];
                        for (int i = 1; i < r; i++) begin
                            shift_reg[i] <= shift_reg[i-1];
                        end
                    end
                end

                assign out_vec[r*DATA_W +: DATA_W] = shift_reg[r-1];
            end
        end
    endgenerate

endmodule
