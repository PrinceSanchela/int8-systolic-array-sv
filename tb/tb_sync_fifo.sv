// =============================================================================
// Testbench: tb_sync_fifo
// Description: Verifies full/empty flags, wrap-around, FWFT, and simultaneous R+W.
// =============================================================================
`timescale 1ns / 1ps

module tb_sync_fifo;
    localparam int DATA_W = 16;
    localparam int DEPTH  = 8;

    logic                      clk;
    logic                      rst_n;
    logic                      wr_en;
    logic [DATA_W-1:0]         wr_data;
    logic                      rd_en;
    logic [DATA_W-1:0]         rd_data;
    logic                      full;
    logic                      empty;
    logic [$clog2(DEPTH+1)-1:0] count;

    sync_fifo #(.DATA_W(DATA_W), .DEPTH(DEPTH)) dut (.*);

    initial clk = 1'b0;
    always #5 clk = ~clk;

    logic [DATA_W-1:0] ref_q [0:1023];
    int head = 0;
    int tail = 0;
    int pass_cnt = 0;
    int fail_cnt = 0;

    task automatic step(input logic w, input logic [DATA_W-1:0] wd, input logic r);
        logic can_r, can_w;
        begin
            @(negedge clk);
            wr_en   = w;
            wr_data = wd;
            rd_en   = r;
            #1;
            can_r = r && !empty;
            can_w = w && (!full || r);

            if (can_r) begin
                if (rd_data !== ref_q[head]) begin
                    $display("[FAIL] FIFO read got %0h exp %0h", rd_data, ref_q[head]);
                    fail_cnt++;
                end else begin
                    pass_cnt++;
                end
            end

            @(posedge clk);
            if (can_r) head++;
            if (can_w) begin
                ref_q[tail] = wd;
                tail++;
            end
            #1;
            if (count !== (tail - head)) begin
                $display("[FAIL] FIFO count got %0d exp %0d", count, tail - head);
                fail_cnt++;
            end
        end
    endtask

    initial begin
        rst_n = 1'b0; wr_en = 1'b0; rd_en = 1'b0; wr_data = '0;
        repeat (3) @(posedge clk);
        rst_n = 1'b1;
        #1;
        if (!empty || full) $fatal(1, "Reset state invalid");

        // Fill to full
        for (int i = 0; i < DEPTH; i++) step(1'b1, 16'h1000 + i, 1'b0);
        if (!full) $fatal(1, "FIFO should be full");

        // Attempt overflow write (must be ignored)
        step(1'b1, 16'hDEAD, 1'b0);

        // Simultaneous R+W while full (must succeed and stay full)
        step(1'b1, 16'hBEEF, 1'b1);
        if (!full) $fatal(1, "FIFO should remain full after sim R+W");

        // Drain completely
        for (int i = 0; i < DEPTH; i++) step(1'b0, 16'h0, 1'b1);
        if (!empty) $fatal(1, "FIFO should be empty");

        // Randomized stress (multiple wrap-arounds)
        for (int i = 0; i < 300; i++) begin
            logic rw;
            logic rr;
            logic [DATA_W-1:0] rv;
            rw = $urandom_range(0, 1);
            rr = $urandom_range(0, 1);
            rv = $urandom;
            step(rw, rv, rr);
        end

        // Final drain
        while (!empty) step(1'b0, 16'h0, 1'b1);

        $display("========================================");
        $display("[tb_sync_fifo] PASS=%0d  FAIL=%0d", pass_cnt, fail_cnt);
        $display("========================================");
        if (fail_cnt != 0) $fatal(1, "tb_sync_fifo failed!");
        $finish;
    end
endmodule
