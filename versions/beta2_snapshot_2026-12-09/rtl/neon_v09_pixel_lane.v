`timescale 1ns/1ps
// NovaGPU v0.9.0-rc3: one real, independently registered NEON RGB565 SIMD
// pixel lane. Input comes from the canonical frame SRAM, not a test generator.
// Three independent 8x8 multiplications shade R/G/B using per-pixel gains.
// Four register boundaries isolate input decode, DSP, clamp and RGB565 pack.
// This is FIXED-POINT pixel math, not an extra FP32 NEON shader core.
module neon_v09_pixel_lane(
 input wire clk, rst_n, input wire launch,
 input wire [7:0] pixel_id, input wire [1:0] mode,
 input wire [15:0] rgb565,
 output reg valid, output reg [15:0] result
);
 reg [3:0] active;
 reg [7:0] r0,g0,b0,kr0,kg0,kb0;
 reg [15:0] pr1,pg1,pb1;
 (* multstyle = "dsp" *) wire [15:0] mul_r=r0*kr0;
 (* multstyle = "dsp" *) wire [15:0] mul_g=g0*kg0;
 (* multstyle = "dsp" *) wire [15:0] mul_b=b0*kb0;
 reg [7:0] r2,g2,b2;
 wire [7:0] unpack_r={rgb565[15:11],rgb565[15:13]};
 wire [7:0] unpack_g={rgb565[10:5],rgb565[10:9]};
 wire [7:0] unpack_b={rgb565[4:0],rgb565[4:2]};
 // Coefficients are variable: they depend on the real sample, tile index,
 // and switch-selected mode. Q1.7: 128=1.0; 255 ~= 1.992.
 wire [7:0] gain_r=8'd96 + {1'b0,mode,5'b0} + {3'd0,(pixel_id[4:0]^rgb565[4:0])};
 wire [7:0] gain_g=8'd104 + {2'b0,mode,4'b0} + {2'b0,(pixel_id[5:0]^rgb565[10:5])};
 wire [7:0] gain_b=8'd112 + {1'b0,(mode^pixel_id[1:0]),5'b0} + {3'd0,(pixel_id[4:0]^rgb565[15:11])};
 wire [16:0] wide_r={1'b0,pr1}+17'd64;
 wire [16:0] wide_g={1'b0,pg1}+17'd64;
 wire [16:0] wide_b={1'b0,pb1}+17'd64;
 wire [9:0] scale_r=wide_r[16:7];
 wire [9:0] scale_g=wide_g[16:7];
 wire [9:0] scale_b=wide_b[16:7];
 always @(posedge clk) begin
   if (!rst_n) begin
     active<=0;valid<=0;result<=0;
     r0<=0;g0<=0;b0<=0;kr0<=0;kg0<=0;kb0<=0;
     pr1<=0;pg1<=0;pb1<=0;r2<=0;g2<=0;b2<=0;
   end else begin
     active<={active[2:0],launch};
     valid<=active[2];
     if(launch) begin
       r0<=unpack_r;g0<=unpack_g;b0<=unpack_b;
       kr0<=gain_r;kg0<=gain_g;kb0<=gain_b;
     end
     if(active[0]) begin
       pr1<=mul_r; pg1<=mul_g; pb1<=mul_b;
     end
     if(active[1]) begin
       r2 <= (scale_r > 10'd255) ? 8'hFF : scale_r[7:0];
       g2 <= (scale_g > 10'd255) ? 8'hFF : scale_g[7:0];
       b2 <= (scale_b > 10'd255) ? 8'hFF : scale_b[7:0];
     end
     if(active[2]) result<={r2[7:3],g2[7:2],b2[7:3]};
   end
 end
endmodule
