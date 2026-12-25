// =============================================================================
// Module:  systolic_accel_top
// Project: MTIA-Lite Systolic Array AI Accelerator
// Description:
//   Top-level parameterized INT8 weight-stationary matrix-multiply accelerator.
//   Integrates:
//     - Control FSM (accel_controller)
//     - Diagonal input wavefront skew buffer (input_skew_buffer)
//     - N x N MAC systolic array (systolic_array)
//     - Column output deskew buffer (output_deskew_buffer)
//     - Per-lane fused post-processing unit (bias + ReLU + shift + INT8 sat)
//     - Exact latency-matched valid pipeline for zero-error backpressure
//     - Performance counters (total cycles, active MAC cycles)
// =============================================================================
`timescale 1ns / 1ps

module systolic_accel_top #(
    parameter int N      = 4,
    parameter int DATA_W = 8,
    parameter int ACC_W  = 32
) (
    input  logic                 clk,
    input  logic                 rst_n,

    // Control / Configuration interface (CSR-style)
    input  logic                 start_load,
    input  logic                 start_compute,
    input  logic [15:0]          num_rows,
    input  logic                 bias_en,
    input  logic                 relu_en,
    input  logic [4:0]           shift_amt,
    input  logic [N*ACC_W-1:0]   bias_vec,

    // Weight streaming interface (load bottom row W[N-1] first -> top row W[0] last)
    input  logic                 w_valid,
    output logic                 w_ready,
    input  logic [N*DATA_W-1:0]  w_data,

    // Activation streaming interface (one row A[m][0..N-1] per handshake)
    input  logic                 act_valid,
    output logic                 act_ready,
    input  logic [N*DATA_W-1:0]  act_data,

    // Output streaming interface (one aligned row C[m][0..N-1] per handshake)
    output logic                 out_valid,
    input  logic                 out_ready,
    output logic [N*ACC_W-1:0]   out_acc_data,
    output logic [N*DATA_W-1:0]  out_quant_data,

    // Status & performance monitors
    output logic                 busy,
    output logic                 done,
    output logic [31:0]          perf_total_cycles,
    output logic [31:0]          perf_active_cycles
);

    localparam int ARRAY_LATENCY = 2 * N - 1;

    logic                 load_weight_en;
    logic                 array_en;
    logic                 act_accept;
    logic                 feed_valid;
    logic [2:0]           state_dbg;

    logic [N*DATA_W-1:0]  act_skewed;
    logic [N*ACC_W-1:0]   psum_raw;
    logic [N*ACC_W-1:0]   psum_deskewed;

    // Valid pipeline aligned with skew (0..N-1) + array (N) + deskew (N-1..0)
    logic [ARRAY_LATENCY-1:0] valid_pipe;
    logic                     pp_valid_in;
    /* verilator lint_off UNUSEDSIGNAL */
    logic [N-1:0]             pp_valid_out;
    /* verilator lint_on UNUSEDSIGNAL */
    logic [N*ACC_W-1:0]       pp_acc_data;
    logic [N*DATA_W-1:0]      pp_quant_data;

    // Elastic output FIFO decouples array pipeline from downstream backpressure
    localparam int FIFO_W = N * (ACC_W + DATA_W);
    logic              out_fifo_full;
    logic              out_fifo_empty;
    logic              out_fifo_wr_en;
    logic              out_fifo_rd_en;
    logic [FIFO_W-1:0] out_fifo_wdata;
    logic [FIFO_W-1:0] out_fifo_rdata;
    logic              ctrl_done_raw;
    logic              pipe_ready;

    // Ready signals
    assign w_ready    = (state_dbg == 3'd1); // S_LOAD_WEIGHTS
    assign act_ready  = act_accept;
    assign pipe_ready = !out_fifo_full;

    // Controller FSM
    accel_controller #(
        .N (N)
    ) u_ctrl (
        .clk            (clk),
        .rst_n          (rst_n),
        .start_load     (start_load),
        .w_valid        (w_valid),
        .start_compute  (start_compute),
        .act_valid      (act_valid),
        .out_ready      (pipe_ready),
        .num_rows       (num_rows),
        .load_weight_en (load_weight_en),
        .array_en       (array_en),
        .act_accept     (act_accept),
        .feed_valid     (feed_valid),
        .busy           (busy),
        .done           (ctrl_done_raw),
        .state_dbg      (state_dbg)
    );

    // Input diagonal skew buffer
    input_skew_buffer #(
        .N      (N),
        .DATA_W (DATA_W)
    ) u_skew (
        .clk     (clk),
        .rst_n   (rst_n),
        .en      (array_en),
        .in_vec  (act_data),
        .out_vec (act_skewed)
    );

    // Core N x N systolic array
    systolic_array #(
        .N      (N),
        .DATA_W (DATA_W),
        .ACC_W  (ACC_W)
    ) u_array (
        .clk          (clk),
        .rst_n        (rst_n),
        .en           (array_en),
        .load_weight  (load_weight_en),
        .w_in_vec     (w_data),
        .act_in_vec   (act_skewed),
        .psum_out_vec (psum_raw)
    );

    // Output deskew buffer
    output_deskew_buffer #(
        .N     (N),
        .ACC_W (ACC_W)
    ) u_deskew (
        .clk     (clk),
        .rst_n   (rst_n),
        .en      (array_en),
        .in_vec  (psum_raw),
        .out_vec (psum_deskewed)
    );

    // Valid shift pipeline advances identically with array_en (backpressure-safe)
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            valid_pipe <= '0;
        end else if (array_en) begin
            valid_pipe <= {valid_pipe[ARRAY_LATENCY-2:0], feed_valid};
        end
    end

    assign pp_valid_in = valid_pipe[ARRAY_LATENCY-1];

    // Per-column fused post-processing units
    genvar j;
    generate
        for (j = 0; j < N; j++) begin : gen_pp
            post_process_unit #(
                .ACC_W  (ACC_W),
                .DATA_W (DATA_W)
            ) u_pp (
                .clk       (clk),
                .rst_n     (rst_n),
                .en        (array_en),
                .valid_in  (pp_valid_in),
                .bias_en   (bias_en),
                .relu_en   (relu_en),
                .shift_amt (shift_amt),
                .acc_in    ($signed(psum_deskewed[j*ACC_W +: ACC_W])),
                .bias_in   ($signed(bias_vec[j*ACC_W +: ACC_W])),
                .valid_out (pp_valid_out[j]),
                .acc_out   (pp_acc_data[j*ACC_W +: ACC_W]),
                .quant_out (pp_quant_data[j*DATA_W +: DATA_W])
            );
        end
    endgenerate

    // Elastic FWFT output FIFO (AXI-Stream compliant: out_valid never depends on out_ready)
    assign out_fifo_wr_en = pp_valid_out[0] & array_en;
    assign out_fifo_rd_en = out_ready & !out_fifo_empty;
    assign out_fifo_wdata = {pp_acc_data, pp_quant_data};

    sync_fifo #(
        .DATA_W (FIFO_W),
        .DEPTH  (16)
    ) u_out_fifo (
        .clk     (clk),
        .rst_n   (rst_n),
        .wr_en   (out_fifo_wr_en),
        .wr_data (out_fifo_wdata),
        .rd_en   (out_fifo_rd_en),
        .rd_data (out_fifo_rdata),
        .full    (out_fifo_full),
        .empty   (out_fifo_empty),
        /* verilator lint_off PINCONNECTEMPTY */
        .count   ()
        /* verilator lint_on PINCONNECTEMPTY */
    );

    assign out_valid      = !out_fifo_empty;
    assign out_quant_data = out_fifo_rdata[N*DATA_W-1:0];
    assign out_acc_data   = out_fifo_rdata[FIFO_W-1:N*DATA_W];

    // Latch done until output FIFO has drained
    logic done_pending;
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            done_pending <= 1'b0;
        end else if (ctrl_done_raw) begin
            done_pending <= 1'b1;
        end else if (done_pending && out_fifo_empty) begin
            done_pending <= 1'b0;
        end
    end
    assign done = done_pending && out_fifo_empty;

    // Hardware performance counters (reset on start_compute)
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            perf_total_cycles  <= '0;
            perf_active_cycles <= '0;
        end else if (start_compute && !busy) begin
            perf_total_cycles  <= '0;
            perf_active_cycles <= '0;
        end else if (busy) begin
            perf_total_cycles <= perf_total_cycles + 32'd1;
            if (array_en) begin
                perf_active_cycles <= perf_active_cycles + 32'd1;
            end
        end
    end

endmodule
