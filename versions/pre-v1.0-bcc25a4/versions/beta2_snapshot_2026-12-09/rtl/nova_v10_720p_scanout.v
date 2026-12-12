`timescale 1ns/1ps
// RGB565 scanout of 320x180 framebuffer to 1280x720 video by exact 4x4
// nearest-neighbor repeat. Uses one READ per output pixel (single-port bank).
// Inputs x/y are active-video pixel coordinates; external timing generates
// DE, HS and VS. Outputs are delayed ONE pixel clock to match sync RAM reads.
// No general 720p framebuffer is allocated.
module nova_v10_720p_scanout(
  input wire clk,rst_n,
  input wire [10:0] x,input wire [9:0] y,
  input wire de_in,hs_in,vs_in,input wire frame_valid,
  output wire scan_en, output wire [15:0] scan_addr,
  input wire [15:0] scan_color,
  output reg de_out,hs_out,vs_out,
  output reg [7:0] r_out,g_out,b_out
);
  wire pixel_in_bounds=de_in && x<11'd1280 && y<10'd720;
  wire [7:0] sy=y[9:2];
  wire [8:0] sx=x[10:2];
  // 320 = 256 + 64; two constant shifts, no multiplier/DSP needed.
  wire [15:0] row_start=({8'd0,sy}<<8)+({8'd0,sy}<<6);
  assign scan_addr=row_start+{7'd0,sx};
  assign scan_en=pixel_in_bounds && frame_valid;
  reg de_d,hs_d,vs_d,valid_d;
  wire [23:0] unpacked={scan_color[15:11],scan_color[15:13],
                         scan_color[10:5],scan_color[10:9],
                         scan_color[4:0],scan_color[4:2]};
  always @(posedge clk)begin
    if(!rst_n)begin
      de_d<=0;hs_d<=0;vs_d<=0;valid_d<=0;
      de_out<=0;hs_out<=0;vs_out<=0;
      r_out<=0;g_out<=0;b_out<=0;
    end else begin
      de_d<=pixel_in_bounds;hs_d<=hs_in;vs_d<=vs_in;
      valid_d<=frame_valid;
      de_out<=de_d;hs_out<=hs_d;vs_out<=vs_d;
      if(de_d && valid_d) {r_out,g_out,b_out}<=unpacked;
      else {r_out,g_out,b_out}<=24'd0;
    end
  end
endmodule
