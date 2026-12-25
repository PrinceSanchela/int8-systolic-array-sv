// =============================================================================
// Module:  output_deskew_buffer
// Project: MTIA-Lite Systolic Array AI Accelerator
// Description:
//   Output deskew alignment buffer for systolic array partial sums.
//   Delays column c by (N - 1 - c) cycles so an entire output row C[m][0..N-1]
//   emerges aligned on the same clock cycle.
// =============================================================================
`timescale 1ns / 1ps

module output_deskew_buffer #(
    parameter int N     = 4,
    parameter int ACC_W = 32
) (
    input  logic                 clk,
    input  logic                 rst_n,
    input  logic                 en,
    input  logic [N*ACC_W-1:0]   in_vec,
    output logic [N*ACC_W-1:0]   out_vec
);

    genvar c;
    generate
        for (c = 0; c < N; c++) begin : gen_col
            localparam int DELAY = N - 1 - c;
            if (DELAY == 0) begin : gen_bypass
                assign out_vec[c*ACC_W +: ACC_W] = in_vec[c*ACC_W +: ACC_W];
            end else begin : gen_delay
                logic [ACC_W-1:0] shift_reg [0:DELAY-1];

                always_ff @(posedge clk) begin
                    if (!rst_n) begin
                        for (int i = 0; i < DELAY; i++) begin
                            shift_reg[i] <= '0;
                        end
                    end else if (en) begin
                        shift_reg[0] <= in_vec[c*ACC_W +: ACC_W];
                        for (int i = 1; i < DELAY; i++) begin
                            shift_reg[i] <= shift_reg[i-1];
                        end
                    end
                end

                assign out_vec[c*ACC_W +: ACC_W] = shift_reg[DELAY-1];
            end
        end
    endgenerate

endmodule
