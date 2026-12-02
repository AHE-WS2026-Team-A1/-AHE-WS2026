// mac_lane.v -- one multiply-accumulate lane with fault-injection points
// Fault sites: product bits  SITE_BASE + 0 .. SITE_BASE + PW-1
//              adder bits    SITE_BASE + PW .. SITE_BASE + PW + ACC_BITS-1
(* use_dsp = "no" *)   // build the multiplier from LUTs, so every internal wire exists
module mac_lane #(
    parameter W_BITS    = 8,
    parameter A_BITS    = 8,
    parameter ACC_BITS  = 32,
    parameter SITE_BASE = 0
) (
    input  wire                         clk,
    input  wire                         rst_n,
    input  wire                         clear,   // set the running total to 0
    input  wire                         en,      // add one product this clock tick
    input  wire signed [W_BITS-1:0]     w,
    input  wire signed [A_BITS-1:0]     x,
    output reg  signed [ACC_BITS-1:0]   acc,
    // fault injection (tie fi_en to 0 for normal use)
    input  wire                         fi_en,
    input  wire [9:0]                   fi_sel,
    input  wire                         fi_val
);
    localparam PW = W_BITS + A_BITS;

    wire signed [PW-1:0] prod_raw = w * x;
    wire signed [PW-1:0] prod;
    saboteur #(.W(PW), .BASE(SITE_BASE)) s_prod (
        .din(prod_raw), .fi_en(fi_en), .fi_sel(fi_sel), .fi_val(fi_val), .dout(prod));

    wire signed [ACC_BITS-1:0] sum_raw = acc + prod;
    wire signed [ACC_BITS-1:0] sum;
    saboteur #(.W(ACC_BITS), .BASE(SITE_BASE + PW)) s_sum (
        .din(sum_raw), .fi_en(fi_en), .fi_sel(fi_sel), .fi_val(fi_val), .dout(sum));

    always @(posedge clk) begin
        if (!rst_n)      acc <= 0;
        else if (clear)  acc <= 0;
        else if (en)     acc <= sum;
    end
endmodule
