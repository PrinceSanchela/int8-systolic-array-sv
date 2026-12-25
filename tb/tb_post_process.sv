// =============================================================================
// Testbench: tb_post_process
// Description: Verifies bias add, ReLU, round-half-up shift, & INT8 saturation.
// =============================================================================
`timescale 1ns / 1ps

module tb_post_process;
    localparam int ACC_W  = 32;
    localparam int DATA_W = 8;

    logic                     clk;
    logic                     rst_n;
    logic                     en;
    logic                     valid_in;
    logic                     bias_en;
    logic                     relu_en;
    logic [4:0]               shift_amt;
    logic signed [ACC_W-1:0]  acc_in;
    logic signed [ACC_W-1:0]  bias_in;
    logic                     valid_out;
    logic signed [ACC_W-1:0]  acc_out;
    logic signed [DATA_W-1:0] quant_out;

    post_process_unit #(.ACC_W(ACC_W), .DATA_W(DATA_W)) dut (.*);

    initial clk = 1'b0;
    always #5 clk = ~clk;

    int pass_cnt = 0;
    int fail_cnt = 0;

    task automatic check_pp(
        input logic signed [ACC_W-1:0]  a,
        input logic signed [ACC_W-1:0]  b,
        input logic                     be,
        input logic                     re,
        input logic [4:0]               sh,
        input logic signed [ACC_W-1:0]  exp_a,
        input logic signed [DATA_W-1:0] exp_q
    );
        begin
            @(negedge clk);
            en        = 1'b1;
            valid_in  = 1'b1;
            acc_in    = a;
            bias_in   = b;
            bias_en   = be;
            relu_en   = re;
            shift_amt = sh;
            @(posedge clk); #1;
            if (!valid_out || (acc_out !== exp_a) || (quant_out !== exp_q)) begin
                $display("[FAIL] a=%0d b=%0d be=%0b re=%0b sh=%0d -> got (%0d,%0d) exp (%0d,%0d)",
                         a, b, be, re, sh, acc_out, quant_out, exp_a, exp_q);
                fail_cnt++;
            end else begin
                pass_cnt++;
            end
        end
    endtask

    initial begin
        rst_n = 1'b0; en = 1'b0; valid_in = 1'b0;
        bias_en = 1'b0; relu_en = 1'b0; shift_amt = 5'd0;
        acc_in = '0; bias_in = '0;
        repeat (3) @(posedge clk);
        rst_n = 1'b1;

        // 1. Passthrough no shift
        check_pp( 32'sd42,   32'sd0,   1'b0, 1'b0, 5'd0, 32'sd42,   8'sd42);
        // 2. Positive saturation (+127)
        check_pp( 32'sd500,  32'sd0,   1'b0, 1'b0, 5'd0, 32'sd500,  8'sd127);
        // 3. Negative saturation (-128)
        check_pp(-32'sd500,  32'sd0,   1'b0, 1'b0, 5'd0, -32'sd500, -8'sd128);
        // 4. ReLU clamp
        check_pp(-32'sd500,  32'sd100, 1'b1, 1'b1, 5'd0, 32'sd0,    8'sd0);
        // 5. Bias + positive ReLU
        check_pp(-32'sd50,   32'sd100, 1'b1, 1'b1, 5'd0, 32'sd50,   8'sd50);
        // 6. Round-half-up shift=2: (10 + 2) >> 2 = 3
        check_pp( 32'sd10,   32'sd0,   1'b0, 1'b0, 5'd2, 32'sd10,   8'sd3);
        // 7. Round-half-up shift=2: (9 + 2) >> 2 = 2
        check_pp( 32'sd9,    32'sd0,   1'b0, 1'b0, 5'd2, 32'sd9,    8'sd2);
        // 8. Negative shift=3: (-16 + 4) >>> 3 = -2
        check_pp(-32'sd16,   32'sd0,   1'b0, 1'b0, 5'd3, -32'sd16, -8'sd2);

        $display("========================================");
        $display("[tb_post_process] PASS=%0d  FAIL=%0d", pass_cnt, fail_cnt);
        $display("========================================");
        if (fail_cnt != 0) $fatal(1, "tb_post_process failed!");
        $finish;
    end
endmodule
