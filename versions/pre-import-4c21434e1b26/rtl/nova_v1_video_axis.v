`timescale 1ns/1ps
// 16-bit RGB565 stream -> AXI4-Stream Video (one pixel/beat, RGB888).
// SOF=tuser[0], EOL=tlast. Backpressure propagates without changing data.
// Connect to video-processing/HDMI/DisplayPort IP, NOT to raw PHY wires.
module nova_v1_video_axis(
  input wire rst_n,
  input wire in_valid,output wire in_ready,
  input wire [10:0] in_x,input wire [9:0] in_y,
  input wire [15:0] in_rgb565,input wire in_line_last,
  output wire m_axis_tvalid,input wire m_axis_tready,
  output wire [23:0] m_axis_tdata,
  output wire m_axis_tuser,output wire m_axis_tlast
);
  assign in_ready=rst_n && m_axis_tready;
  assign m_axis_tvalid=rst_n && in_valid;
  assign m_axis_tdata={{in_rgb565[15:11],in_rgb565[15:13]},
                       {in_rgb565[10:5],in_rgb565[10:9]},
                       {in_rgb565[4:0],in_rgb565[4:2]}};
  assign m_axis_tuser=(in_x==0 && in_y==0);
  assign m_axis_tlast=in_line_last;
endmodule
