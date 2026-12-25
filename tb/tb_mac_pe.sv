// =============================================================================
// Testbench: tb_mac_pe
// Description: Directed + randomized self-checking unit test for mac_pe.
// =============================================================================
`timescale 1ns / 1ps

module tb_mac_pe;
    localparam int DATA_W = 8;
    localparam int ACC_W  = 32;

    logic                     clk;
    logic                     rst_n;
    logic                     en;
    logic                     load_weight;
    logic signed [DATA_W-1:0] w_in;
    logic signed [DATA_W-1:0] act_in;
    logic signed [ACC_W-1:0]  psum_in;
    logic signed [DATA_W-1:0] w_out;
    logic signed [DATA_W-1:0] act_out;
    logic signed [ACC_W-1:0]  psum_out;

    mac_pe #(.DATA_W(DATA_W), .ACC_W(ACC_W)) dut (.*);

    initial clk = 1'b0;
    always #5 clk = ~clk;

    int pass_cnt = 0;
    int fail_cnt = 0;

    task automatic check_mac(
        input logic signed [DATA_W-1:0] w,
        input logic signed [DATA_W-1:0] a,
        input logic signed [ACC_W-1:0]  p
    );
        logic signed [ACC_W-1:0] exp_p;
        begin
            // Load stationary weight
            @(negedge clk);
            load_weight = 1'b1;
            en          = 1'b0;
            w_in        = w;
            @(posedge clk); #1;
            if (w_out !== w) begin
                $display("[FAIL] weight load: got %0d expected %0d", w_out, w);
                fail_cnt++;
            end

            // Compute MAC
            @(negedge clk);
            load_weight = 1'b0;
            en          = 1'b1;
            act_in      = a;
            psum_in     = p;
            exp_p       = p + (a * w);
            @(posedge clk); #1;

            if ((psum_out !== exp_p) || (act_out !== a)) begin
                $display("[FAIL] w=%0d a=%0d p=%0d -> got p=%0d a=%0d, exp p=%0d",
                         w, a, p, psum_out, act_out, exp_p);
                fail_cnt++;
            end else begin
                pass_cnt++;
            end
        end
    endtask

    initial begin
        rst_n = 1'b0; en = 1'b0; load_weight = 1'b0;
        w_in = '0; act_in = '0; psum_in = '0;
        repeat (3) @(posedge clk);
        rst_n = 1'b1;

        // Directed corner cases
        check_mac(8'sd0,    8'sd0,    32'sd0);
        check_mac(-8'sd128, -8'sd128, 32'sd0);      // +16384
        check_mac(-8'sd128,  8'sd127, -32'sd100);   // -16356
        check_mac( 8'sd127,  8'sd127,  32'sd10000); // +26129
        check_mac(-8'sd1,    8'sd55,   32'sd55);    // 0

        // Randomized regression
        for (int i = 0; i < 200; i++) begin
            logic signed [DATA_W-1:0] rw;
            logic signed [DATA_W-1:0] ra;
            logic signed [ACC_W-1:0]  rp;
            rw = $urandom_range(0, 255) - 128;
            ra = $urandom_range(0, 255) - 128;
            rp = $random;
            check_mac(rw, ra, rp);
        end

        $display("========================================");
        $display("[tb_mac_pe] PASS=%0d  FAIL=%0d", pass_cnt, fail_cnt);
        $display("========================================");
        if (fail_cnt != 0) $fatal(1, "tb_mac_pe failed!");
        $finish;
    end
endmodule
