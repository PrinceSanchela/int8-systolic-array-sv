// =============================================================================
// Module:  systolic_array
// Project: MTIA-Lite Systolic Array AI Accelerator
// Description:
//   Parameterized N x N weight-stationary 2D systolic array.
//     - Weights shift top -> bottom when load_weight=1.
//     - Activations flow left -> right (row r fed into PE(r, 0)).
//     - Partial sums accumulate top -> bottom (0 fed into PE(0, c)).
// =============================================================================
`timescale 1ns / 1ps

module systolic_array #(
    parameter int N      = 4,
    parameter int DATA_W = 8,
    parameter int ACC_W  = 32
) (
    input  logic                 clk,
    input  logic                 rst_n,
    input  logic                 en,
    input  logic                 load_weight,
    input  logic [N*DATA_W-1:0]  w_in_vec,
    input  logic [N*DATA_W-1:0]  act_in_vec,
    output logic [N*ACC_W-1:0]   psum_out_vec
);

    // Inter-PE wiring grids (packed inside generate indices for tool portability)
    /* verilator lint_off UNUSEDSIGNAL */
    logic signed [DATA_W-1:0] w_wire    [0:N][0:N-1];
    logic signed [DATA_W-1:0] act_wire  [0:N-1][0:N];
    /* verilator lint_on UNUSEDSIGNAL */
    logic signed [ACC_W-1:0]  psum_wire [0:N][0:N-1];

    genvar r, c;
    generate
        // Top-edge boundary conditions: weights in, zero partial sums in
        for (c = 0; c < N; c++) begin : gen_top_boundary
            assign w_wire[0][c]    = $signed(w_in_vec[c*DATA_W +: DATA_W]);
            assign psum_wire[0][c] = '0;
            assign psum_out_vec[c*ACC_W +: ACC_W] = psum_wire[N][c];
        end

        // Left-edge boundary condition: skewed activations in
        for (r = 0; r < N; r++) begin : gen_left_boundary
            assign act_wire[r][0] = $signed(act_in_vec[r*DATA_W +: DATA_W]);
        end

        // N x N Processing Element mesh
        for (r = 0; r < N; r++) begin : gen_row
            for (c = 0; c < N; c++) begin : gen_col
                mac_pe #(
                    .DATA_W (DATA_W),
                    .ACC_W  (ACC_W)
                ) u_pe (
                    .clk         (clk),
                    .rst_n       (rst_n),
                    .en          (en),
                    .load_weight (load_weight),
                    .w_in        (w_wire[r][c]),
                    .act_in      (act_wire[r][c]),
                    .psum_in     (psum_wire[r][c]),
                    .w_out       (w_wire[r+1][c]),
                    .act_out     (act_wire[r][c+1]),
                    .psum_out    (psum_wire[r+1][c])
                );
            end
        end
    endgenerate

endmodule
