`timescale 1ns/1ps
// tb_fault_campaign.v -- inject chosen stuck-at faults, one at a time, and print one CSV line each
//
// CSV columns: site,value,region,alarm_images,correct,pred_changed,harmful,ending_abft
//   alarm_images : images on which ABFT raised the alarm
//   correct      : images classified correctly (vs labels)
//   pred_changed : images whose prediction differs from the fault-free (golden) prediction
//   harmful      : 1 if correct drops by more than 1 percentage point vs fault-free
//   ending_abft  : rescued (harmful + alarm), missed (harmful, no alarm),
//                  false_alarm (harmless + alarm), harmless (no effect seen)
// BIST is not connected yet; it is added in the next step.
module tb_fault_campaign;
    localparam N_IMG = 100, N_IN = 196, N_OUT = 10;   // 100 images keep the simulation short
    localparam N_FAULTS = 16;

    reg clk = 0, rst_n = 0, start = 0, x_we = 0;
    reg [7:0] x_addr = 0, x_data = 0;
    reg [3:0] score_sel = 0;
    reg fi_en = 0, fi_val = 0;
    reg [9:0] fi_sel = 0;
    wire busy, done, abft_alarm, abft_err1, abft_err2;
    wire [3:0] pred;
    wire signed [31:0] score_out;

    nn_accel dut (.clk(clk), .rst_n(rst_n), .x_we(x_we), .x_addr(x_addr), .x_data(x_data),
                  .start(start), .busy(busy), .done(done), .pred(pred),
                  .abft_alarm(abft_alarm), .abft_err1(abft_err1), .abft_err2(abft_err2),
                  .score_sel(score_sel), .score_out(score_out),
                  .fi_en(fi_en), .fi_sel(fi_sel), .fi_val(fi_val));

    always #5 clk = ~clk;

    reg [7:0] images [0:500*N_IN-1];
    reg [7:0] labels [0:499];
    reg [7:0] gpred  [0:499];

    // chosen fault list: {site, value}
    reg [9:0] f_site [0:N_FAULTS-1];
    reg       f_val  [0:N_FAULTS-1];

    integer f, img, i, alarms, correct, changed, correct0;

    task run_images;
        begin
            alarms = 0; correct = 0; changed = 0;
            for (img = 0; img < N_IMG; img = img + 1) begin
                for (i = 0; i < N_IN; i = i + 1) begin
                    @(negedge clk); x_we = 1; x_addr = i; x_data = images[img*N_IN + i];
                end
                @(negedge clk); x_we = 0;
                start = 1; @(negedge clk); start = 0;
                @(posedge done); @(negedge clk);
                if (abft_alarm)               alarms  = alarms + 1;
                if (pred == labels[img][3:0]) correct = correct + 1;
                if (pred != gpred[img][3:0])  changed = changed + 1;
            end
        end
    endtask

    function [87:0] region(input [9:0] s);
        begin
            if      (s < 192) region = "mac_lane";
            else if (s < 320) region = "bias_add";
            else if (s < 352) region = "requant";
            else if (s < 356) region = "argmax";
            else              region = "abft_lane";
        end
    endfunction

    initial begin
        $readmemh("images.mem", images);
        $readmemh("labels.mem", labels);
        $readmemh("golden_pred.mem", gpred);

        // a small sample over all regions: low and high bits, both stuck values
        f_site[0]  = 10'd3;    f_val[0]  = 1;   // lane 0 product bit 3
        f_site[1]  = 10'd14;   f_val[1]  = 0;   // lane 0 product bit 14
        f_site[2]  = 10'd16;   f_val[2]  = 1;   // lane 0 adder bit 0
        f_site[3]  = 10'd45;   f_val[3]  = 1;   // lane 0 adder bit 29
        f_site[4]  = 10'd100;  f_val[4]  = 0;   // lane 2 adder bit 4
        f_site[5]  = 10'd192;  f_val[5]  = 1;   // bias add lane 0 bit 0
        f_site[6]  = 10'd215;  f_val[6]  = 1;   // bias add lane 0 bit 23
        f_site[7]  = 10'd223;  f_val[7]  = 0;   // bias add lane 0 bit 31 (sign)
        f_site[8]  = 10'd320;  f_val[8]  = 1;   // requant lane 0 bit 0
        f_site[9]  = 10'd326;  f_val[9]  = 1;   // requant lane 0 bit 6
        f_site[10] = 10'd334;  f_val[10] = 0;   // requant lane 1 bit 6
        f_site[11] = 10'd352;  f_val[11] = 0;   // argmax bit 0
        f_site[12] = 10'd355;  f_val[12] = 1;   // argmax bit 3
        f_site[13] = 10'd358;  f_val[13] = 1;   // ABFT lane product bit 2
        f_site[14] = 10'd390;  f_val[14] = 0;   // ABFT lane adder bit 10
        f_site[15] = 10'd411;  f_val[15] = 1;   // ABFT lane adder bit 31

        repeat (3) @(negedge clk); rst_n = 1;

        // fault-free reference run
        fi_en = 0; run_images; correct0 = correct;
        $display("fault-free: correct %0d / %0d, alarms %0d, changed %0d", correct, N_IMG, alarms, changed);
        $display("site,value,region,alarm_images,correct,pred_changed,harmful,ending_abft");

        for (f = 0; f < N_FAULTS; f = f + 1) begin
            fi_sel = f_site[f]; fi_val = f_val[f]; fi_en = 1;
            run_images;
            fi_en = 0;
            $display("%0d,%0d,%0s,%0d,%0d,%0d,%0d,%0s",
                f_site[f], f_val[f], region(f_site[f]), alarms, correct, changed,
                (correct0 - correct) * 100 > N_IMG,
                ((correct0 - correct) * 100 > N_IMG) ? (alarms > 0 ? "rescued" : "missed")
                                                     : (alarms > 0 ? "false_alarm" : "harmless"));
        end
        $display("tb_fault_campaign: done (%0d faults x %0d images)", N_FAULTS, N_IMG);
        $finish;
    end
endmodule
