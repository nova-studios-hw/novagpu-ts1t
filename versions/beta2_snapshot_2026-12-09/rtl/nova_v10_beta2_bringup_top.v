`timescale 1ns/1ps
// NovaGPU TS1T 1.0 Beta-1. ONE physical rendering path:
// 3D vertices -> perspective -> 14 triangle passes -> per-pixel 9-bit Z
// -> lit RGB565 + shadow -> 128-lane NEON pixel SIMD -> RGB565 ping-pong
// framebuffer -> 720p 4x scanout -> OPTIONAL statistics HUD.
// Legacy named prototype modules are not secretly attached to this path.
module nova_v10_beta2_bringup_top #(
  parameter integer CLK_HZ=74250000
)(
  input wire clk,rst_n,input wire [1:0] mode,input wire hud_enable,
  input wire [10:0] x,input wire [9:0] y,
  input wire de_in,hs_in,vs_in,
  output wire de_out,hs_out,vs_out,
  output wire [7:0] r_out,g_out,b_out,
  output wire [127:0] lane_evidence,
  output wire [31:0] simd_groups,simd_lane_ops,
  output wire [31:0] presented_frames,repeated_vsyncs,
  output wire [31:0] last_render_cycles,missed_deadlines,
  output wire [31:0] last_build_cycles,last_depth_writes,last_shadow_writes,
  output wire [7:0] render_fps,present_fps,
  output wire [31:0] verified_frames,
  output wire integrity_fault,fault
);
  wire start_ready,source_ready,source_valid,source_active,source_done;
  wire fb_valid,fb_ready,commit_valid,commit_ready,swap_pulse,frame_done;
  wire frame_valid,engine_fault,address_fault,source_fault;
  wire [15:0] source_color,fb_addr,fb_color;
  wire [31:0] accepted_pixels,written_pixels,frames_started,frames_committed;
  wire [31:0] seconds_elapsed;
  wire [31:0] rt_rays,rt_tests,rt_hits;
  wire launch=start_ready && !source_active && !source_fault;

  nova_v10_beta2_scene_source source(
    .clk(clk),.rst_n(rst_n),.start(launch),
    .valid(source_valid),.ready(source_ready),.color(source_color),
    .active(source_active),.finished(source_done),.fault(source_fault),
    .last_build_cycles(last_build_cycles),
    .last_depth_writes(last_depth_writes),
    .last_shadow_writes(last_shadow_writes),
    .last_ray_count(rt_rays),.last_triangle_tests(rt_tests),.last_ray_hits(rt_hits)
  );
  neon_v10_frame_engine #(.PIXELS(57600),.LANES(128)) engine(
    .clk(clk),.rst_n(rst_n),.start_valid(launch),.start_ready(start_ready),
    .start_mode(mode),.src_valid(source_valid),.src_ready(source_ready),
    .src_color(source_color),.fb_valid(fb_valid),.fb_ready(fb_ready),
    .fb_addr(fb_addr),.fb_color(fb_color),
    .commit_valid(commit_valid),.commit_ready(commit_ready),
    .swap_pulse(swap_pulse),.frame_done(frame_done),
    .lane_evidence(lane_evidence),.simd_groups(simd_groups),
    .simd_lane_ops(simd_lane_ops),.accepted_pixels(accepted_pixels),
    .written_pixels(written_pixels),.frames_started(frames_started),
    .frames_committed(frames_committed),
    .last_render_cycles(last_render_cycles),.missed_deadlines(missed_deadlines),
    .fault(engine_fault)
  );
  wire de_scan,hs_scan,vs_scan;
  wire [7:0] r_scan,g_scan,b_scan;
  nova_v10_video_path video(
    .clk(clk),.rst_n(rst_n),.x(x),.y(y),
    .de_in(de_in),.hs_in(hs_in),.vs_in(vs_in),
    .wr_valid(fb_valid),.wr_ready(fb_ready),
    .wr_addr(fb_addr),.wr_color(fb_color),
    .commit_valid(commit_valid),.commit_ready(commit_ready),
    .de_out(de_scan),.hs_out(hs_scan),.vs_out(vs_scan),
    .r_out(r_scan),.g_out(g_scan),.b_out(b_scan),
    .frame_valid(frame_valid),.swap_pulse(swap_pulse),
    .presented_frames(presented_frames),.repeated_vsyncs(repeated_vsyncs),
    .address_fault(address_fault)
  );
  nova_v10_beta_metrics #(.CLK_HZ(CLK_HZ)) metrics(
    .clk(clk),.rst_n(rst_n),.frame_done(frame_done),
    .frames_committed(frames_committed),.presented_frames(presented_frames),
    .accepted_pixels(accepted_pixels),.written_pixels(written_pixels),
    .simd_groups(simd_groups),.simd_lane_ops(simd_lane_ops),
    .lane_evidence(lane_evidence),.last_depth_writes(last_depth_writes),
    .last_shadow_writes(last_shadow_writes),
    .render_fps(render_fps),.present_fps(present_fps),
    .seconds_elapsed(seconds_elapsed),.integrity_fault(integrity_fault),
    .verified_frames(verified_frames)
  );
  assign fault=engine_fault | address_fault | source_fault;
  nova_v10_beta2_hud hud(
    .clk(clk),.rst_n(rst_n),.enabled(hud_enable),
    .x(x),.y(y),.de_in(de_scan),.hs_in(hs_scan),.vs_in(vs_scan),
    .r_in(r_scan),.g_in(g_scan),.b_in(b_scan),
    .render_fps(render_fps),.present_fps(present_fps),
    .simd_groups(simd_groups),.last_render_cycles(last_render_cycles),
    .last_depth_writes(last_depth_writes),
    .last_shadow_writes(last_shadow_writes),.missed_deadlines(missed_deadlines),
    .fault(fault|integrity_fault),
    .de_out(de_out),.hs_out(hs_out),.vs_out(vs_out),
    .r_out(r_out),.g_out(g_out),.b_out(b_out)
  );
endmodule
