// =============================================================================
// Module:  accel_controller
// Project: MTIA-Lite Systolic Array AI Accelerator
// Description:
//   Control FSM managing accelerator execution phases:
//     IDLE         : Ready for weight loading or activation streaming.
//     LOAD_WEIGHTS : Shifts N rows of stationary weights into the PE mesh.
//     COMPUTE      : Streams activations into the skewed systolic array.
//     DRAIN        : Flushes the remaining (2*N) pipeline stages cleanly.
//     DONE         : Signals completion for one cycle before returning IDLE.
// =============================================================================
`timescale 1ns / 1ps

module accel_controller #(
    parameter int N = 4
) (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        start_load,
    input  logic        w_valid,
    input  logic        start_compute,
    input  logic        act_valid,
    input  logic        out_ready,
    input  logic [15:0] num_rows,
    output logic        load_weight_en,
    output logic        array_en,
    output logic        act_accept,
    output logic        feed_valid,
    output logic        busy,
    output logic        done,
    output logic [2:0]  state_dbg
);

    localparam int PIPE_DEPTH = 2 * N; // 2N-1 array/skew/deskew + 1 post-process
    localparam int LOAD_W     = $clog2(N + 1);
    localparam int DRAIN_W    = $clog2(PIPE_DEPTH + 1);

    typedef enum logic [2:0] {
        S_IDLE         = 3'd0,
        S_LOAD_WEIGHTS = 3'd1,
        S_COMPUTE      = 3'd2,
        S_DRAIN        = 3'd3,
        S_DONE         = 3'd4
    } state_t;

    state_t state, next_state;

    logic [LOAD_W-1:0]  load_cnt;
    logic [15:0]        row_cnt;
    logic [DRAIN_W-1:0] drain_cnt;

    assign state_dbg = state;

    // Next-state logic
    always_comb begin
        next_state = state;
        case (state)
            S_IDLE: begin
                if (start_load) begin
                    next_state = S_LOAD_WEIGHTS;
                end else if (start_compute && (num_rows != 16'd0)) begin
                    next_state = S_COMPUTE;
                end
            end

            S_LOAD_WEIGHTS: begin
                if (w_valid && (load_cnt == LOAD_W'(N - 1))) begin
                    next_state = S_IDLE;
                end
            end

            S_COMPUTE: begin
                if (out_ready && act_valid && (row_cnt == (num_rows - 16'd1))) begin
                    next_state = S_DRAIN;
                end
            end

            S_DRAIN: begin
                if (out_ready && (drain_cnt == DRAIN_W'(PIPE_DEPTH - 1))) begin
                    next_state = S_DONE;
                end
            end

            S_DONE: begin
                next_state = S_IDLE;
            end

            default: next_state = S_IDLE;
        endcase
    end

    // Sequential state & counters
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            state     <= S_IDLE;
            load_cnt  <= '0;
            row_cnt   <= '0;
            drain_cnt <= '0;
        end else begin
            state <= next_state;

            if (state == S_IDLE) begin
                load_cnt  <= '0;
                row_cnt   <= '0;
                drain_cnt <= '0;
            end else begin
                if (state == S_LOAD_WEIGHTS && w_valid) begin
                    load_cnt <= load_cnt + LOAD_W'(1);
                end
                if (state == S_COMPUTE && out_ready && act_valid) begin
                    row_cnt <= row_cnt + 16'd1;
                end
                if (state == S_DRAIN && out_ready) begin
                    drain_cnt <= drain_cnt + DRAIN_W'(1);
                end
            end
        end
    end

    // Output control signals
    always_comb begin
        load_weight_en = (state == S_LOAD_WEIGHTS) && w_valid;
        act_accept     = (state == S_COMPUTE) && out_ready;
        feed_valid     = (state == S_COMPUTE) && out_ready && act_valid;
        array_en       = out_ready && (
                            ((state == S_COMPUTE) && act_valid) ||
                            (state == S_DRAIN)
                         );
        busy           = (state != S_IDLE);
        done           = (state == S_DONE);
    end

endmodule
