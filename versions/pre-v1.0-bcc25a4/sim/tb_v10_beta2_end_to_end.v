`timescale 1ns/1ps
// FULL ACTIVE 3D pipeline regression (not synthetic source data):
// 3D transform, projected shadow, SRAM Z test/color, sequential source
// handshakes, 450*128 independent NEON lanes, ALL 57600 framebuffer writes,
// commit gating, real VSync swap, sampled 720p output, integrity monitor.
module tb_v10_beta2_end_to_end;
  reg clk=0; always #5 clk=~clk;
  reg rst_n=0;
  reg [1:0] mode=0;
  reg hud_enable=0;
  reg [10:0] x=0;
  reg [9:0] y=0;
  reg de_in=0,hs_in=0,vs_in=0;
  wire de_out,hs_out,vs_out;
  wire [7:0] r_out,g_out,b_out;
  wire [127:0] lane_evidence;
  wire [31:0] simd_groups,simd_lane_ops,presented_frames,repeated_vsyncs;
  wire [31:0] last_render_cycles,missed_deadlines;
  wire [31:0] last_build_cycles,last_depth_writes,last_shadow_writes;
  wire [7:0] render_fps,present_fps;
  wire [31:0] verified_frames;
  wire integrity_fault,fault;
  reg [15:0] expected[0:57599];
  integer cycles=0,writes=0;
  nova_v10_beta2_bringup_top dut(
    .clk(clk),.rst_n(rst_n),.mode(mode),.hud_enable(hud_enable),
    .x(x),.y(y),.de_in(de_in),.hs_in(hs_in),.vs_in(vs_in),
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
  always @(posedge clk)begin
    cycles<=cycles+1;
    if(cycles>3200000)$fatal(1,"Beta full frame timeout");
    if(rst_n && dut.fb_valid && dut.fb_ready)begin
      if(writes>=57600 || dut.fb_addr!==writes ||
         dut.fb_color!==expected[writes])
        $fatal(1,"end-to-end pixel=%0d addr=%0d got=%h expected=%h",
          writes,dut.fb_addr,dut.fb_color,expected[writes]);
      writes<=writes+1;
    end
    if(rst_n && fault)$fatal(1,"Beta renderer or framebuffer fault");
  end
  function [23:0] expand565;
    input [15:0] p;
    begin
      expand565={p[15:11],p[15:13],p[10:5],p[10:9],p[4:0],p[4:2]};
    end
  endfunction
  task check_pixel;
    input [10:0] xx;
    input [9:0] yy;
    input integer index;
    begin
      @(negedge clk);x=xx;y=yy;de_in=1;
      repeat(8)begin @(posedge clk);#1;end
      if(!de_out || {r_out,g_out,b_out}!==expand565(expected[index]))
        $fatal(1,"scanout x=%0d y=%0d pixel=%0d got=%h exp=%h",
          xx,yy,index,{r_out,g_out,b_out},expand565(expected[index]));
    end
  endtask
  initial begin
    $readmemh("beta2_frame0_mode0.hex",expected);
    repeat(6)@(negedge clk);rst_n=1;
    // The source self-starts with the engine. Wait for complete SIMD commit.
    wait(dut.commit_valid);
    if(writes!=57600 || dut.accepted_pixels!=57600 ||
       dut.written_pixels!=57600 || simd_groups!=450 ||
       simd_lane_ops!=57600 || lane_evidence!={128{1'b1}} ||
       last_depth_writes<10000 || last_shadow_writes<100 ||
       dut.rt_rays!=280 || dut.rt_tests<280 || dut.rt_hits<10 ||
       fault)
      $fatal(1,"Beta frame work incomplete: writes=%0d groups=%0d ops=%0d Z=%0d SH=%0d render=%0d",
        writes,simd_groups,simd_lane_ops,last_depth_writes,
        last_shadow_writes,last_render_cycles);
    // Commit is held until the next VSync event on the video input.
    repeat(8)begin @(posedge clk);#1;
      if(dut.start_ready || dut.frame_done || presented_frames!=0)
        $fatal(1,"uncommitted or premature framebuffer swap");
    end
    if(last_render_cycles==0 || last_render_cycles>3200000)
      $fatal(1,"Beta2 invalid render cycle count: %0d",last_render_cycles);
    // 60 FPS is a separate PERFORMANCE gate; do not invent a digital PASS.
    $display("INFO: beta2 cycles=%0d 60fps_budget=1237500 deadline_misses=%0d",last_render_cycles,missed_deadlines);
    @(negedge clk);vs_in=1;
    repeat(4)@(posedge clk);
    @(negedge clk);vs_in=0;
    repeat(6)begin @(posedge clk);#1;end
    if(presented_frames!=1 || verified_frames!=1 || integrity_fault || fault)
      $fatal(1,"Beta swap/integrity failure: present=%0d valid=%0d err=%b",
        presented_frames,verified_frames,integrity_fault);
    // Scan native 320x180 pixels through 720p 4x scaling and RGB565 unpack.
    check_pixel(11'd0,10'd0,0);
    check_pixel(11'd320,10'd200,50*320+80);
    check_pixel(11'd1000,10'd600,150*320+250);
    check_pixel(11'd1279,10'd719,57599);
    $display("PASS: beta2 full 3D->Z/REAL-TTU-RAYS->128 NEON->57600 RGB565->VSync framebuffer->720p; verified=%0d cycles=%0d",
      verified_frames,last_render_cycles);
    $finish;
  end
endmodule
