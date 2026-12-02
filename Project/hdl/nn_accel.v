// nn_accel.v -- int8 MLP 196-32-10 with 4 MAC lanes and one ABFT checksum lane
//
// Integer rules (identical to quantize_int8.m / export_mem.m):
//   layer 1 : acc1 = W1q*x + b1q
//             a1   = min(127, (max(acc1,0) + 2^(SH1-1)) >> SH1)     (ReLU + requantization)
//   layer 2 : acc2 = W2q*a1 + b2q
//   answer  : argmax(acc2), lowest index wins a tie
// ABFT     : sum(acc1) must equal c1*x + s1, sum(acc2) must equal c2*a1 + s2
//
// Fault sites (fi_sel), each bit can be forced to fi_val when fi_en = 1:
//     0 .. 191   MAC lanes 0..3: product bits (16) + adder bits (32), 48 per lane
//   192 .. 319   bias adder outputs of lanes 0..3 (32 bits each)
//   320 .. 351   requantization outputs of lanes 0..3 (8 bits each)
//   352 .. 355   argmax result (4 bits)
//   356 .. 411   ABFT lane: product bits (24) + adder bits (32)
//
// Usage: write the 196 pixels with x_we/x_addr/x_data, pulse start, wait for done.
module nn_accel #(
    parameter SH1 = 10                     // requantization shift from quantize_int8.m
) (
    input  wire        clk,
    input  wire        rst_n,
    // input image buffer (196 pixels, 0..127)
    input  wire        x_we,
    input  wire [7:0]  x_addr,
    input  wire [7:0]  x_data,
    // control
    input  wire        start,
    output reg         busy,
    output reg         done,               // one-clock pulse
    // results
    output reg  [3:0]  pred,               // predicted digit 0..9
    output reg         abft_alarm,         // 1 = checksum mismatch in layer 1 or 2
    output reg         abft_err1,
    output reg         abft_err2,
    input  wire [3:0]  score_sel,          // read one of the 10 output scores
    output wire signed [31:0] score_out,
    // fault injection (from fi_ctrl; tie fi_en to 0 for normal use)
    input  wire        fi_en,
    input  wire [9:0]  fi_sel,
    input  wire        fi_val
);
    localparam N_IN = 196, N_H = 32, N_OUT = 10, LANES = 4;

    // ---------------- memories (loaded from the files written by export_mem.m)
    reg  [7:0]  w1_mem [0:N_H*N_IN-1];     // neuron by neuron, 196 weights each
    reg  [7:0]  w2_mem [0:N_OUT*N_H-1];    // neuron by neuron, 32 weights each
    reg  [31:0] b1_mem [0:N_H-1];
    reg  [31:0] b2_mem [0:N_OUT-1];
    reg  [31:0] c1_mem [0:N_IN-1];         // ABFT checksum row, layer 1
    reg  [31:0] c2_mem [0:N_H-1];          // ABFT checksum row, layer 2
    reg  [31:0] s_mem  [0:1];              // ABFT bias sums s1, s2
    initial begin
        $readmemh("w1.mem", w1_mem);
        $readmemh("w2.mem", w2_mem);
        $readmemh("b1.mem", b1_mem);
        $readmemh("b2.mem", b2_mem);
        $readmemh("c1.mem", c1_mem);
        $readmemh("c2.mem", c2_mem);
        $readmemh("sums.mem", s_mem);
    end

    reg  [7:0]  x_buf [0:N_IN-1];          // input image
    reg  [7:0]  h_buf [0:N_H-1];           // hidden activations a1
    reg  signed [31:0] score [0:N_OUT-1];  // output scores acc2
    assign score_out = score[score_sel];

    always @(posedge clk) if (x_we) x_buf[x_addr] <= x_data;

    // ---------------- state machine
    localparam S_IDLE = 0, S_L1_CLR = 1, S_L1_MAC = 2, S_L1_WB = 3, S_L1_CHK = 4,
               S_L2_CLR = 5, S_L2_MAC = 6, S_L2_WB = 7, S_L2_CHK = 8, S_DONE = 9;
    reg [3:0]  state;
    reg [7:0]  idx;                        // input index inside one pass
    reg [3:0]  grp;                        // group of 4 neurons
    reg signed [31:0] sum_acc;             // sum of all neuron results of the layer

    wire in_l1 = (state == S_L1_CLR) || (state == S_L1_MAC);
    wire mac_en = (state == S_L1_MAC) || (state == S_L2_MAC);
    wire clr    = (state == S_L1_CLR) || (state == S_L2_CLR);

    // ---------------- 4 MAC lanes
    wire signed [31:0] lane_acc [0:LANES-1];
    genvar l;
    generate for (l = 0; l < LANES; l = l + 1) begin : g_lane
        wire [5:0] n1 = grp*LANES + l;                 // neuron in layer 1 (0..31)
        wire [5:0] n2 = grp*LANES + l;                 // neuron in layer 2 (0..11)
        wire [7:0] w_l1 = w1_mem[n1*N_IN + idx];
        wire [7:0] w_l2 = (n2 < N_OUT) ? w2_mem[n2*N_H + idx] : 8'd0;
        wire [7:0] w_sel = in_l1 ? w_l1 : w_l2;
        wire [7:0] x_sel = in_l1 ? x_buf[idx] : h_buf[idx[4:0]];
        mac_lane #(.W_BITS(8), .A_BITS(8), .ACC_BITS(32), .SITE_BASE(l*48)) u_lane (
            .clk(clk), .rst_n(rst_n), .clear(clr), .en(mac_en),
            .w(w_sel), .x(x_sel), .acc(lane_acc[l]),
            .fi_en(fi_en), .fi_sel(fi_sel), .fi_val(fi_val));
    end endgenerate

    // ---------------- ABFT lane: c*x, computed once per layer (during group 0)
    wire signed [31:0] abft_acc;
    wire [31:0] c_sel = in_l1 ? c1_mem[idx] : c2_mem[idx[4:0]];
    wire [7:0]  ax_sel = in_l1 ? x_buf[idx] : h_buf[idx[4:0]];
    mac_lane #(.W_BITS(16), .A_BITS(8), .ACC_BITS(32), .SITE_BASE(356)) u_abft (
        .clk(clk), .rst_n(rst_n), .clear(clr && grp == 0), .en(mac_en && grp == 0),
        .w(c_sel[15:0]), .x(ax_sel), .acc(abft_acc),
        .fi_en(fi_en), .fi_sel(fi_sel), .fi_val(fi_val));

    // ---------------- requantization (ReLU + shift + clamp)
    function [7:0] requant(input signed [31:0] v);
        reg signed [31:0] r;
        begin
            r = (v < 0) ? 32'sd0 : v;
            r = (r + (32'sd1 <<< (SH1-1))) >>> SH1;
            requant = (r > 127) ? 8'd127 : r[7:0];
        end
    endfunction

    // results of the current group, with bias added, then requantized
    wire signed [31:0] pre [0:LANES-1];
    wire        [7:0]  rq  [0:LANES-1];
    generate for (l = 0; l < LANES; l = l + 1) begin : g_pre
        wire [5:0] n = grp*LANES + l;
        wire signed [31:0] pre_raw = lane_acc[l] +
            ((state == S_L1_WB) ? $signed(b1_mem[n]) : (n < N_OUT ? $signed(b2_mem[n]) : 32'sd0));
        saboteur #(.W(32), .BASE(192 + l*32)) s_pre (
            .din(pre_raw), .fi_en(fi_en), .fi_sel(fi_sel), .fi_val(fi_val), .dout(pre[l]));
        saboteur #(.W(8), .BASE(320 + l*8)) s_rq (
            .din(requant(pre[l])), .fi_en(fi_en), .fi_sel(fi_sel), .fi_val(fi_val), .dout(rq[l]));
    end endgenerate

    // argmax over the 10 scores (lowest index wins a tie), with fault sites on its result
    reg  [3:0] best;
    integer k;
    always @(*) begin
        best = 0;
        for (k = 1; k < N_OUT; k = k + 1)
            if (score[k] > score[best]) best = k;
    end
    wire [3:0] best_f;
    saboteur #(.W(4), .BASE(352)) s_argmax (
        .din(best), .fi_en(fi_en), .fi_sel(fi_sel), .fi_val(fi_val), .dout(best_f));

    integer j;
    always @(posedge clk) begin
        if (!rst_n) begin
            state <= S_IDLE; busy <= 0; done <= 0; idx <= 0; grp <= 0; sum_acc <= 0;
            pred <= 0; abft_alarm <= 0; abft_err1 <= 0; abft_err2 <= 0;
        end else begin
            done <= 0;
            case (state)
            S_IDLE: if (start) begin
                        busy <= 1; grp <= 0; sum_acc <= 0;
                        abft_err1 <= 0; abft_err2 <= 0; abft_alarm <= 0;
                        state <= S_L1_CLR;
                    end
            // ---------- layer 1: 8 groups x 196 inputs
            S_L1_CLR: begin idx <= 0; state <= S_L1_MAC; end
            S_L1_MAC: if (idx == N_IN-1) state <= S_L1_WB; else idx <= idx + 1;
            S_L1_WB:  begin
                        for (j = 0; j < LANES; j = j + 1)
                            h_buf[grp*LANES + j] <= rq[j];
                        sum_acc <= sum_acc + pre[0] + pre[1] + pre[2] + pre[3];
                        if (grp == N_H/LANES - 1) state <= S_L1_CHK;
                        else begin grp <= grp + 1; state <= S_L1_CLR; end
                      end
            S_L1_CHK: begin
                        abft_err1 <= (sum_acc != abft_acc + $signed(s_mem[0]));
                        sum_acc <= 0; grp <= 0; state <= S_L2_CLR;
                      end
            // ---------- layer 2: 3 groups x 32 inputs (lanes 2,3 idle in the last group)
            S_L2_CLR: begin idx <= 0; state <= S_L2_MAC; end
            S_L2_MAC: if (idx == N_H-1) state <= S_L2_WB; else idx <= idx + 1;
            S_L2_WB:  begin
                        for (j = 0; j < LANES; j = j + 1)
                            if (grp*LANES + j < N_OUT) score[grp*LANES + j] <= pre[j];
                        sum_acc <= sum_acc + pre[0] + pre[1] + pre[2] + pre[3];
                        if (grp == 2) state <= S_L2_CHK;
                        else begin grp <= grp + 1; state <= S_L2_CLR; end
                      end
            S_L2_CHK: begin
                        abft_err2 <= (sum_acc != abft_acc + $signed(s_mem[1]));
                        pred <= best_f;
                        state <= S_DONE;
                      end
            S_DONE:   begin
                        abft_alarm <= abft_err1 | abft_err2;
                        busy <= 0; done <= 1; state <= S_IDLE;
                      end
            default:  state <= S_IDLE;
            endcase
        end
    end
endmodule
