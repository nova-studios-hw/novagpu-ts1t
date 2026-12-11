`timescale 1ns/1ps
// Stage 4: physically unrolled 128-cell RGB565 SIMD postprocess.
// ALL cells compute combinationally on the same sample group; their
// results are captured in write_combine on the PROCESS clock edge.
// This is 128 RGB565 integer color lanes, NOT 128 FP32 NEON lanes.
// Word layout {Z16,RGB565}; color biases saturate, Z16 is preserved.
module nova_v1_neon_simd128 (
  input wire [4095:0] words_in,
  input wire [127:0] active_in,
  input wire [4:0] red_bias, blue_bias,
  input wire [5:0] green_bias,
  output wire [4095:0] words_out
);
  genvar k;
  generate for(k=0;k<128;k=k+1)begin: g_cell
    wire [31:0] w = words_in[32*k +: 32];
    wire [5:0] r = {1'b0,w[15:11]} + {1'b0,red_bias};
    wire [6:0] g = {1'b0,w[10:5]} + {1'b0,green_bias};
    wire [5:0] b = {1'b0,w[4:0]} + {1'b0,blue_bias};
    wire [15:0] rgb = {r>6'd31 ? 5'd31 : r[4:0],
                         g>7'd63 ? 6'd63 : g[5:0],
                         b>6'd31 ? 5'd31 : b[4:0]};
    assign words_out[32*k +: 32] = active_in[k] ? {w[31:16],rgb} : 32'd0;
  end endgenerate
endmodule
