// saboteur.v -- fault-injection point on a W-bit net
// Bit b of the net is fault site (BASE + b). When fi_en = 1 and fi_sel selects that
// site, the bit is forced to fi_val (stuck-at-0 or stuck-at-1); otherwise it passes.
module saboteur #(
    parameter W    = 8,
    parameter BASE = 0
) (
    input  wire [W-1:0] din,
    input  wire         fi_en,
    input  wire [9:0]   fi_sel,
    input  wire         fi_val,
    output wire [W-1:0] dout
);
    genvar b;
    generate for (b = 0; b < W; b = b + 1) begin : g_bit
        assign dout[b] = (fi_en && fi_sel == BASE + b) ? fi_val : din[b];
    end endgenerate
endmodule
