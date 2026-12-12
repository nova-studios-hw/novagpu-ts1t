`timescale 1ns/1ps
// NovaGPU Beta 2 TTU candidate for Cyclone 10 LP FPGA Vision CX1.
// This package has ONE active Quartus .qpf: lane_v10_beta2.qpf. This drives an perspective-correct vertices and interpolated
// Z-buffer RGB565 triangles through 128 parallel fixed-point NEON ALUs and the new
// 320x180 ping-pong SRAM -> 4x 720p scanout path. NOT a generic programmable 3D GPU.
module lane(
  input wire clk,reset_n,input wire [2:0] enable_in,
  input wire vs_in,hs_in,de_in,input wire [7:0] r_in,g_in,b_in,
  output wire vs_out,hs_out,de_out,output wire [7:0] r_out,g_out,b_out,
  output wire clk_o,output wire [2:0] led
);
  (* async_reg="true" *) reg [1:0] reset_sync;
  (* async_reg="true" *) reg [2:0] sw_meta,sw_sync;
  always @(posedge clk or negedge reset_n) begin
    if(!reset_n)reset_sync<=2'b00;
    else reset_sync<={reset_sync[0],1'b1};
  end
  wire reset_ok=reset_sync[1];
  always @(posedge clk) begin
    if(!reset_ok)begin sw_meta<=0;sw_sync<=0;end
    else begin sw_meta<=enable_in;sw_sync<=sw_meta;end
  end

  // Coordinates of the active 1280x720 input stream supplied by the lab.
  // The video receiver provides the sync cadence; this design does not
  // generate HDMI/VGA timing. It follows the historical FPGA Vision mapping.
  reg [10:0] x;
  reg [9:0] y;
  reg last_de,last_vs;
  wire [10:0] scan_x=last_de ? x:11'd0;
  always @(posedge clk) begin
    if(!reset_ok)begin x<=0;y<=0;last_de<=0;last_vs<=0;end
    else begin
      last_de<=de_in;
      last_vs<=vs_in;
      if(!de_in)x<=0;
      else if(x<11'd1279)x<=x+1'b1;
      if(vs_in!=last_vs)y<=0;
      else if(last_de && !de_in && y<10'd719)y<=y+1'b1;
    end
  end

  wire [127:0] lane_evidence;
  wire [31:0] simd_groups,simd_lane_ops,presented_frames,repeated_vsyncs;
  wire [31:0] last_render_cycles,missed_deadlines;
  wire fault,integrity_fault;
  wire [31:0] last_build_cycles,last_depth_writes,last_shadow_writes;
  wire [31:0] verified_frames;
  wire [7:0] render_fps,present_fps;
  // Switches 0/1 select the per-lane NEON color mode;
  // switch 2 hides the on-screen integration/throughput HUD.
  wire [1:0] selected_mode=sw_sync[1:0];
  wire hud_enable=!sw_sync[2];
  nova_v10_beta2_bringup_top demo(
    .clk(clk),.rst_n(reset_ok),.mode(selected_mode),.hud_enable(hud_enable),
    .x(scan_x),.y(y),.de_in(de_in),.hs_in(hs_in),.vs_in(vs_in),
    .de_out(de_out),.hs_out(hs_out),.vs_out(vs_out),
    .r_out(r_out),.g_out(g_out),.b_out(b_out),
    .lane_evidence(lane_evidence),.simd_groups(simd_groups),
    .simd_lane_ops(simd_lane_ops),.presented_frames(presented_frames),
    .repeated_vsyncs(repeated_vsyncs),
    .last_render_cycles(last_render_cycles),.missed_deadlines(missed_deadlines),
    .last_build_cycles(last_build_cycles),.last_depth_writes(last_depth_writes),
    .last_shadow_writes(last_shadow_writes),
    .render_fps(render_fps),.present_fps(present_fps),
    .verified_frames(verified_frames),
    .integrity_fault(integrity_fault),.fault(fault)
  );
  assign clk_o=clk;
  // LED 0: NEON groups processed; LED 1: fully verified presented frames;
  // LED 2: sticky renderer/memory/integration error.
  assign led={fault|integrity_fault,(|verified_frames),(|simd_groups)};
endmodule
