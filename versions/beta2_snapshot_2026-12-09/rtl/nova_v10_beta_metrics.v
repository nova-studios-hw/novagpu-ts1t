`timescale 1ns/1ps
// NovaGPU 1.0 Beta-1: hardware frame accounting, NOT browser video FPS.
// Observe completed GPU frames and VS-presented frames in a fixed clock
// interval.  A one-second interval assumes the lab pixel clock is 74.25 MHz.
// No extra RAM or hardware multiplier is allocated by this block.
module nova_v10_beta_metrics #(
  parameter integer CLK_HZ=74250000,
  parameter integer PIXELS=57600,
  parameter integer GROUPS=450,
  parameter integer COUNTER_W=$clog2(CLK_HZ+1)
)(
  input wire clk,rst_n,frame_done,
  input wire [31:0] frames_committed,presented_frames,
  input wire [31:0] accepted_pixels,written_pixels,
  input wire [31:0] simd_groups,simd_lane_ops,
  input wire [127:0] lane_evidence,
  input wire [31:0] last_depth_writes,last_shadow_writes,
  output reg [7:0] render_fps,present_fps,
  output reg [31:0] seconds_elapsed,
  output reg integrity_fault,
  output reg [31:0] verified_frames
);
  reg [COUNTER_W-1:0] interval_ticks;
  reg [7:0] committed_in_window,presented_in_window;
  reg [31:0] committed_prev,groups_prev,ops_prev,presented_prev;
  wire committed_event=(frames_committed!=committed_prev);
  wire reached_end=(interval_ticks==CLK_HZ-1);
  wire [7:0] inc_render=(committed_in_window==8'hff) ? 8'hff : committed_in_window+8'd1;
  wire [7:0] inc_present=(presented_in_window==8'hff) ? 8'hff : presented_in_window+8'd1;
  always @(posedge clk)begin
    if(!rst_n)begin
      interval_ticks<=0;
      committed_in_window<=0;presented_in_window<=0;
      committed_prev<=0;groups_prev<=0;ops_prev<=0;presented_prev<=0;
      render_fps<=0;present_fps<=0;seconds_elapsed<=0;
      integrity_fault<=0;verified_frames<=0;
    end else begin
      committed_prev<=frames_committed;
      if(reached_end)begin
        interval_ticks<=0;
        render_fps<=committed_event ? inc_render : committed_in_window;
        present_fps<=frame_done ? inc_present : presented_in_window;
        committed_in_window<=0;
        presented_in_window<=0;
        if(seconds_elapsed!=32'hffffffff)seconds_elapsed<=seconds_elapsed+1'b1;
      end else begin
        interval_ticks<=interval_ticks+1'b1;
        if(committed_event && committed_in_window!=8'hff)
          committed_in_window<=committed_in_window+1'b1;
        if(frame_done && presented_in_window!=8'hff)
          presented_in_window<=presented_in_window+1'b1;
      end
      // Transaction-level integration invariant: a published frame must have
      // accepted/written EVERY source pixel, traversed EVERY physical NEON
      // lane in EVERY group, and actually performed depth-tested work.
      // The reference cubes have both shadow and visible depth writes.
      if(frame_done)begin
        if(accepted_pixels!=PIXELS || written_pixels!=PIXELS ||
           lane_evidence!={128{1'b1}} ||
           (simd_groups-groups_prev)!=GROUPS ||
           (simd_lane_ops-ops_prev)!=PIXELS ||
           (presented_frames-presented_prev)!=32'd1 ||
           last_depth_writes==0 || last_shadow_writes==0)
          integrity_fault<=1'b1;
        else if(verified_frames!=32'hffffffff)
          verified_frames<=verified_frames+1'b1;
        groups_prev<=simd_groups;
        ops_prev<=simd_lane_ops;
        presented_prev<=presented_frames;
      end
    end
  end
endmodule
