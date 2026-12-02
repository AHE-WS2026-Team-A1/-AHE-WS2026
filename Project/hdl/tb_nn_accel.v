`timescale 1ns/1ps
// tb_nn_accel.v -- runs the 500 test images and compares with the MATLAB golden files
module tb_nn_accel;
    localparam N_IMG = 500, N_IN = 196, N_OUT = 10;

    reg clk = 0, rst_n = 0, start = 0, x_we = 0;
    reg [7:0] x_addr = 0, x_data = 0;
    reg [3:0] score_sel = 0;
    wire busy, done, abft_alarm, abft_err1, abft_err2;
    wire [3:0] pred;
    wire signed [31:0] score_out;

    nn_accel dut (.clk(clk), .rst_n(rst_n), .x_we(x_we), .x_addr(x_addr), .x_data(x_data),
                  .start(start), .busy(busy), .done(done), .pred(pred),
                  .abft_alarm(abft_alarm), .abft_err1(abft_err1), .abft_err2(abft_err2),
                  .score_sel(score_sel), .score_out(score_out),
                  .fi_en(1'b0), .fi_sel(10'd0), .fi_val(1'b0));   // no fault

    always #5 clk = ~clk;                       // 100 MHz

    reg [7:0]  images [0:N_IMG*N_IN-1];
    reg [7:0]  labels [0:N_IMG-1];
    reg [7:0]  gpred  [0:N_IMG-1];
    reg [31:0] gscore [0:N_IMG*N_OUT-1];
    integer img, i, o, score_err, pred_err, correct, alarms;

    initial begin
        $readmemh("images.mem", images);
        $readmemh("labels.mem", labels);
        $readmemh("golden_pred.mem", gpred);
        $readmemh("golden_scores.mem", gscore);
        score_err = 0; pred_err = 0; correct = 0; alarms = 0;

        repeat (3) @(negedge clk); rst_n = 1;

        for (img = 0; img < N_IMG; img = img + 1) begin
            // load the image
            for (i = 0; i < N_IN; i = i + 1) begin
                @(negedge clk); x_we = 1; x_addr = i; x_data = images[img*N_IN + i];
            end
            @(negedge clk); x_we = 0;
            // run
            start = 1; @(negedge clk); start = 0;
            @(posedge done); @(negedge clk);
            // compare
            for (o = 0; o < N_OUT; o = o + 1) begin
                score_sel = o; #1;
                if (score_out !== $signed(gscore[img*N_OUT + o])) begin
                    score_err = score_err + 1;
                    if (score_err <= 5)
                        $display("SCORE MISMATCH img %0d out %0d: hw=%0d golden=%0d",
                                 img, o, score_out, $signed(gscore[img*N_OUT + o]));
                end
            end
            if (pred !== gpred[img][3:0]) pred_err = pred_err + 1;
            if (pred == labels[img][3:0]) correct = correct + 1;
            if (abft_alarm) alarms = alarms + 1;
        end

        $display("--------------------------------------------------");
        $display("images              : %0d", N_IMG);
        $display("score mismatches    : %0d", score_err);
        $display("prediction mismatch : %0d", pred_err);
        $display("correct (vs labels) : %0d / %0d", correct, N_IMG);
        $display("ABFT alarms         : %0d (must be 0 on a healthy chip)", alarms);
        if (score_err == 0 && pred_err == 0 && alarms == 0)
            $display("tb_nn_accel: PASS (bit-exact with MATLAB)");
        else
            $display("tb_nn_accel: FAIL");
        $display("--------------------------------------------------");
        $finish;
    end
endmodule
