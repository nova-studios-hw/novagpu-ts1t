`timescale 1ns/1ps
// Stage12 differential HDL test. The reference module is the untouched
// Stage11 tile renderer. Both see the SAME operations and must export
// identical 256-word tiles, counters and Z/depth outcomes despite latency.
module tb_stage12_uv_timing;
 reg clk=0; always #5 clk=~clk;
 reg rst_n=0,profile_standard=1,neon_enable=0;
 reg tri_ground=0,shadow_enable=1,shadow_hit=1;
 reg [4:0] neon_red_bias=0,neon_blue_bias=0;
 reg [5:0] neon_green_bias=0;
 reg begin_valid=0,tri_valid=0,finish_valid=0,tex_valid=0;
 reg [5:0] tile_x=0,tile_y=0;
 reg [423:0] tri_data=0;
 reg [3:0] tex_u=0,tex_v=0;
 reg [15:0] tex_rgb565=16'hffff;
 wire old_br,new_br,old_tr,new_tr,old_fr,new_fr,old_tx,new_tx;
 wire old_pv,new_pv,old_ib,new_ib,old_last,new_last;
 wire [9:0] old_px,new_px;
 wire [8:0] old_py,new_py;
 wire [15:0] old_pc,new_pc,old_pz,new_pz;
 wire old_idle,new_idle,old_done,new_done;
 wire [31:0] old_tested,new_tested,old_passed,new_passed;
 integer old_count=0,new_count=0;
 reg [52:0] old_outputs[0:255],new_outputs[0:255];
 nova_v1_stage11_uv_tile_ref ref_tile(
 .clk(clk),.rst_n(rst_n),.profile_standard(profile_standard),
 .neon_enable(neon_enable),.tri_ground(tri_ground),
 .shadow_enable(shadow_enable),.shadow_hit(shadow_hit),
 .neon_red_bias(neon_red_bias),.neon_blue_bias(neon_blue_bias),
 .neon_green_bias(neon_green_bias),
 .begin_valid(begin_valid),.begin_ready(old_br),.tile_x(tile_x),.tile_y(tile_y),
 .tri_valid(tri_valid),.tri_ready(old_tr),.tri_data(tri_data),
 .finish_valid(finish_valid),.finish_ready(old_fr),
 .tex_valid(tex_valid),.tex_ready(old_tx),
 .tex_u(tex_u),.tex_v(tex_v),.tex_rgb565(tex_rgb565),
 .pixel_valid(old_pv),.pixel_ready(1'b1),.pixel_x(old_px),.pixel_y(old_py),
 .pixel_color(old_pc),.pixel_z(old_pz),
 .pixel_in_bounds(old_ib),.pixel_last(old_last),
 .idle(old_idle),.tile_done(old_done),
 .fragments_tested(old_tested),.fragments_passed(old_passed));
 nova_v1_stage8_uv_tile new_tile(
 .clk(clk),.rst_n(rst_n),.profile_standard(profile_standard),
 .neon_enable(neon_enable),.tri_ground(tri_ground),
 .shadow_enable(shadow_enable),.shadow_hit(shadow_hit),
 .neon_red_bias(neon_red_bias),.neon_blue_bias(neon_blue_bias),
 .neon_green_bias(neon_green_bias),
 .begin_valid(begin_valid),.begin_ready(new_br),.tile_x(tile_x),.tile_y(tile_y),
 .tri_valid(tri_valid),.tri_ready(new_tr),.tri_data(tri_data),
 .finish_valid(finish_valid),.finish_ready(new_fr),
 .tex_valid(tex_valid),.tex_ready(new_tx),
 .tex_u(tex_u),.tex_v(tex_v),.tex_rgb565(tex_rgb565),
 .pixel_valid(new_pv),.pixel_ready(1'b1),.pixel_x(new_px),.pixel_y(new_py),
 .pixel_color(new_pc),.pixel_z(new_pz),
 .pixel_in_bounds(new_ib),.pixel_last(new_last),
 .idle(new_idle),.tile_done(new_done),
 .fragments_tested(new_tested),.fragments_passed(new_passed));
 always @(posedge clk)begin
   if(rst_n)begin
     if(old_pv)begin
       if(old_count>=256)$fatal(1,"reference emitted too many words");
       old_outputs[old_count]<={old_px,old_py,old_pc,old_pz,old_ib,old_last};
       old_count=old_count+1;
     end
     if(new_pv)begin
       if(new_count>=256)$fatal(1,"new pipeline emitted too many words");
       new_outputs[new_count]<={new_px,new_py,new_pc,new_pz,new_ib,new_last};
       new_count=new_count+1;
     end
   end
 end
 task load_tex(input [15:0] texel);
 integer guard;
 begin
   guard=0;
   @(negedge clk);
   while(!(old_tx&&new_tx))begin
     @(negedge clk); guard=guard+1;
     if(guard>6000)$fatal(1,"tex ready watchdog");
   end
   tex_rgb565=texel;tex_valid=1;
   @(negedge clk);tex_valid=0;
 end
 endtask
 task start_tile;
 integer guard;
 begin
   guard=0;
   @(negedge clk);
   while(!(old_br&&new_br))begin
    @(negedge clk);guard=guard+1;
    if(guard>6000)$fatal(1,"begin ready watchdog");
   end
   begin_valid=1;
   @(negedge clk);begin_valid=0;
 end
 endtask
 task send_triangle(input [15:0] depth,input [15:0] rgb,input ground_bit);
 integer guard;
 begin
   guard=0;
   @(negedge clk);
   while(!(old_tr&&new_tr))begin
    @(negedge clk);guard=guard+1;
    if(guard>25000)$fatal(1,"triangle ready watchdog");
   end
   tri_data=0;
   tri_data[11:0]=0;tri_data[23:12]=0;
   tri_data[35:24]=12'd15;tri_data[47:36]=0;
   tri_data[59:48]=0;tri_data[71:60]=12'd15;
   tri_data[72+:16]=depth;tri_data[88+:16]=depth;
   tri_data[104+:16]=depth;
   tri_data[184+:32]=32'd65536;
   tri_data[280+:32]=32'd65536;
   tri_data[376+:32]=32'd65536;
   tri_data[423:408]=rgb;
   tri_ground=ground_bit;
   tri_valid=1;
   @(negedge clk);tri_valid=0;
 end
 endtask
 task finish_tile;
 integer guard;
 begin
   guard=0;
   @(negedge clk);
   while(!(old_fr&&new_fr))begin
    @(negedge clk);guard=guard+1;
    if(guard>25000)$fatal(1,"finish ready watchdog");
   end
   finish_valid=1;
   @(negedge clk);finish_valid=0;
 end
 endtask
 integer i,guard;
 initial begin
  repeat(7)@(negedge clk);rst_n=1;
  load_tex(16'hbf5a);
  start_tile();
  send_triangle(16'd300,16'hf800,1'b0);
  send_triangle(16'd100,16'h07e0,1'b1);
  send_triangle(16'd400,16'h001f,1'b0);
  finish_tile();
  guard=0;
  while(old_count!=256||new_count!=256)begin
   @(negedge clk);guard=guard+1;
   if(guard>50000)$fatal(1,"export timeout old=%d new=%d",old_count,new_count);
  end
  @(negedge clk);
  for(i=0;i<256;i=i+1)begin
   if(old_outputs[i]!==new_outputs[i])
     $fatal(1,"pixel %0d differs OLD=%h NEW=%h",i,old_outputs[i],new_outputs[i]);
  end
  if(old_tested!==new_tested||old_passed!==new_passed)
   $fatal(1,"counters differ old %0d/%0d new %0d/%0d",
          old_tested,old_passed,new_tested,new_passed);
  if(old_passed==0)$fatal(1,"test must cover some fragments");
  $display("PASS UV tile Stage11/12 differential, 256 pixels, 3 triangles, Z and shadows");
  $finish;
 end
endmodule
