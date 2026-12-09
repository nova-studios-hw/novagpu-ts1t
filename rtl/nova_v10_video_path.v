`timescale 1ns/1ps
// 1.0 alpha functional video path; connect an actual 320x180 pixel producer
// to wr_valid/addr/color and commit when *all* pixels are finished.
// Do not connect legacy 128x128 raster pixels without adapting coordinates.
module nova_v10_video_path(
  input wire clk,rst_n,
  input wire [10:0] x,input wire [9:0] y,
  input wire de_in,hs_in,vs_in,
  input wire wr_valid,output wire wr_ready,
  input wire [15:0] wr_addr,input wire [15:0] wr_color,
  input wire commit_valid,output wire commit_ready,
  output wire de_out,hs_out,vs_out,
  output wire [7:0] r_out,g_out,b_out,
  output wire frame_valid,swap_pulse,
  output wire [31:0] presented_frames,repeated_vsyncs,
  output wire address_fault
);
  wire [15:0] scan_addr,scan_color;
  wire scan_en,pending;
  nova_v10_framebuffer #(.WIDTH(320),.HEIGHT(180),.AW(16)) fb(
    .clk(clk),.rst_n(rst_n),
    .wr_valid(wr_valid),.wr_ready(wr_ready),
    .wr_addr(wr_addr),.wr_color(wr_color),
    .commit_valid(commit_valid),.commit_ready(commit_ready),
    .vsync(vs_in),.scan_en(scan_en),.scan_addr(scan_addr),
    .scan_color(scan_color),.front_valid(frame_valid),
    .swap_pulse(swap_pulse),.pending(pending),
    .presented_frames(presented_frames),.repeated_vsyncs(repeated_vsyncs),
    .address_fault(address_fault)
  );
  nova_v10_720p_scanout scanout(
    .clk(clk),.rst_n(rst_n),.x(x),.y(y),
    .de_in(de_in),.hs_in(hs_in),.vs_in(vs_in),
    .frame_valid(frame_valid),.scan_en(scan_en),
    .scan_addr(scan_addr),.scan_color(scan_color),
    .de_out(de_out),.hs_out(hs_out),.vs_out(vs_out),
    .r_out(r_out),.g_out(g_out),.b_out(b_out)
  );
endmodule
