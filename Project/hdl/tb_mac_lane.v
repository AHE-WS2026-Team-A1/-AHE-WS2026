`timescale 1ns/1ps
module tb_mac_lane;
    reg clk = 0, rst_n = 0, clear = 0, en = 0;
    reg signed [7:0] w, x;
    wire signed [31:0] acc;
    integer i, errors, expected;

    mac_lane dut (.clk(clk), .rst_n(rst_n), .clear(clear), .en(en),
                  .w(w), .x(x), .acc(acc),
                  .fi_en(1'b0), .fi_sel(10'd0), .fi_val(1'b0));   // no fault

    always #5 clk = ~clk;                 // 100 MHz

    initial begin
        errors = 0; expected = 0; w = 0; x = 0;
        repeat (3) @(negedge clk);  rst_n = 1;
        @(negedge clk);  clear = 1;
        @(negedge clk);  clear = 0;  en = 1;

        for (i = 0; i < 200; i = i + 1) begin
            w = (i*37) % 255 - 127;       // -127 .. 127
            x = (i*53) % 128;             // 0 .. 127
            expected = expected + w*x;
            @(negedge clk);
            if (acc !== expected) begin
                errors = errors + 1;
                $display("MISMATCH at %0d: acc=%0d expected=%0d", i, acc, expected);
            end
        end

        if (errors == 0) $display("tb_mac_lane: PASS (200 products)");
        else             $display("tb_mac_lane: FAIL (%0d errors)", errors);
        $finish;
    end
endmodule
