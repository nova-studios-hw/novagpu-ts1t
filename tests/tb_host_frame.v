`timescale 1ns/1ps
module tb_host_frame;
 reg clk=0,rst=0,vs=0,de=0;reg [7:0] red=0;
 reg [511:0] rows[0:23];
 lane dut(.clk(clk),.reset_n(rst),.enable_in(3'd0),.vs_in(vs),.hs_in(1'b0),.de_in(de),
  .r_in(red),.g_in(red),.b_in(red));
 always #5 clk=!clk;
 integer x,y,cycles=0,triangles=0,loads=0,texels=0,writes=0,lit=0,ground=0;
 reg [511:0] face;
 always @(posedge clk)begin
  cycles=cycles+1;
  if(dut.rst_n && dut.state==dut.FAULT)$fatal(1,"fault at %d",cycles);
  if(dut.scene_active)begin
   if(dut.state==dut.TEX_WRITE && dut.tex_ready)begin
    if(dut.host_texel!==rows[15+texels/32][(texels%32)*16+:16])$fatal(1,"texel");
    texels=texels+1;
   end
   if(dut.state==dut.LOAD && dut.load_ok)begin
    if(dut.ray_tri!==rows[loads+1][447:304])$fatal(1,"caster");loads=loads+1;
   end
   if(dut.state==dut.TRIANGLE&&dut.tri_ok)begin
    face=rows[triangles+1];
    if(dut.submitted_geometry!==face[287:0] || dut.scene_matrix!==rows[0] ||
       dut.face_receiver!==face[448] || dut.exposure!==rows[1][451:449])$fatal(1,"scene geometry/transform/material");
    if(dut.submitted_uv[31:0]!=={16'd0,face[471:464],8'd0} ||
       dut.submitted_uv[191:160]!=={16'd0,face[511:504],8'd0})$fatal(1,"UV");
    triangles=triangles+1;
   end
   if(dut.tile_write)begin writes=writes+1;if(dut.tile_rgb!=dut.clear_rgb)lit=lit+1;end
   if(dut.we2 && dut.color2!==4'd0 && dut.address2%307200==0)$fatal(1,"background tint");
   if(dut.core.tile_renderer.t1_valid && dut.core.tile_renderer.t1_shadow &&
      dut.core.tile_renderer.t1_covered)ground=ground+1;
   if(dut.state==dut.PRESENT)begin
    if(triangles!=14||loads!=12||texels!=256||writes!=307200||lit<1000||ground==0)
     $fatal(1,"incomplete tri %d loads %d tex %d writes %d lit %d shadow %d",triangles,loads,texels,writes,lit,ground);
    $display("PASS host scene: triangles=%d TTU=%d texture=%d writes=%d colored=%d shadow fragments=%d cycles=%d",
     triangles,loads,texels,writes,lit,ground,dut.last_render_cycles);$finish;
   end
  end
  if(cycles%500000==0)$display("progress cycles=%d state=%d active=%d pending=%d triangles=%d writes=%d",cycles,dut.state,dut.scene_active,dut.host_link.pending,triangles,writes);
  if(cycles>5500000)$fatal(1,"timeout state=%d",dut.state);
 end
 initial begin
  $readmemh("../tests/scene.hex",rows);repeat(4)@(negedge clk);rst=1;
  repeat(6)@(negedge clk);vs=1;@(negedge clk);vs=0;
  for(y=0;y<96;y=y+1)begin
   for(x=0;x<1024;x=x+1)begin de=1;red={8{rows[y/4][511-x/2]}};@(negedge clk);end
   de=0;repeat(2)@(negedge clk);
  end
  // Use recurring physical VS cadence. A pulse coincident with pending
  // writes can legally miss one swap; the display emits another next frame.
  forever begin repeat(1237500)@(negedge clk);vs=1;@(negedge clk);vs=0;end
 end
endmodule
