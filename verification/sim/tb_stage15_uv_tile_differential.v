`timescale 1ns/1ps
// Differential transaction test. Direct preload is isolated to this bench;
// no force/deposit or simulation-only code is present in the active RTL.
module tb_stage15_uv_tile_differential;
reg clk=0,rst_n=0;
always #5 clk=~clk;
reg profile_standard=1'b1,neon_enable=1'b0,tri_ground=0,shadow_enable=0,shadow_hit=0;
reg [4:0] neon_red_bias=0,neon_blue_bias=0;
reg [5:0] neon_green_bias=0;
reg begin_valid=0,tri_valid=0,finish_valid=0,tex_valid=0;
reg [5:0] tile_x=0,tile_y=0;
reg [423:0] tri_data=0;
reg [3:0] tex_u=0,tex_v=0;
reg [15:0] tex_rgb565=0;
reg pixel_ready_old=0,pixel_ready_new=0;
wire begin_ready_old,tri_ready_old,finish_ready_old,tex_ready_old;
wire begin_ready_new,tri_ready_new,finish_ready_new,tex_ready_new;
wire pixel_valid_old,pixel_valid_new;
wire [9:0] px_old,px_new;
wire [8:0] py_old,py_new;
wire [15:0] col_old,col_new,z_old,z_new;
wire in_bounds_old,in_bounds_new,last_old,last_new,idle_old,idle_new;
wire tile_done_old,tile_done_new;
wire [31:0] tested_old,passed_old,tested_new,passed_new;

nova_v1_stage14s_uv_tile_ref older(
 .clk(clk),.rst_n(rst_n),.profile_standard(profile_standard),
 .neon_enable(neon_enable),.tri_ground(tri_ground),.shadow_enable(shadow_enable),.shadow_hit(shadow_hit),
 .neon_red_bias(neon_red_bias),.neon_green_bias(neon_green_bias),.neon_blue_bias(neon_blue_bias),
 .begin_valid(begin_valid),.begin_ready(begin_ready_old),.tile_x(tile_x),.tile_y(tile_y),
 .tri_valid(tri_valid),.tri_ready(tri_ready_old),.tri_data(tri_data),
 .finish_valid(finish_valid),.finish_ready(finish_ready_old),
 .tex_valid(tex_valid),.tex_ready(tex_ready_old),.tex_u(tex_u),.tex_v(tex_v),.tex_rgb565(tex_rgb565),
 .pixel_valid(pixel_valid_old),.pixel_ready(pixel_ready_old),
 .pixel_x(px_old),.pixel_y(py_old),.pixel_color(col_old),.pixel_z(z_old),
 .pixel_in_bounds(in_bounds_old),.pixel_last(last_old),.idle(idle_old),.tile_done(tile_done_old),
 .fragments_tested(tested_old),.fragments_passed(passed_old));
nova_v1_stage8_uv_tile improved(
 .clk(clk),.rst_n(rst_n),.profile_standard(profile_standard),
 .neon_enable(neon_enable),.tri_ground(tri_ground),.shadow_enable(shadow_enable),.shadow_hit(shadow_hit),
 .neon_red_bias(neon_red_bias),.neon_green_bias(neon_green_bias),.neon_blue_bias(neon_blue_bias),
 .begin_valid(begin_valid),.begin_ready(begin_ready_new),.tile_x(tile_x),.tile_y(tile_y),
 .tri_valid(tri_valid),.tri_ready(tri_ready_new),.tri_data(tri_data),
 .finish_valid(finish_valid),.finish_ready(finish_ready_new),
 .tex_valid(tex_valid),.tex_ready(tex_ready_new),.tex_u(tex_u),.tex_v(tex_v),.tex_rgb565(tex_rgb565),
 .pixel_valid(pixel_valid_new),.pixel_ready(pixel_ready_new),
 .pixel_x(px_new),.pixel_y(py_new),.pixel_color(col_new),.pixel_z(z_new),
 .pixel_in_bounds(in_bounds_new),.pixel_last(last_new),.idle(idle_new),.tile_done(tile_done_new),
 .fragments_tested(tested_new),.fragments_passed(passed_new));
reg [52:0] saved_old[0:255],saved_new[0:255];
integer n_old=0,n_new=0,cycles=0,tests=0,i;
reg [31:0] seed=32'hf00314a5;
reg [15:0] color,depth;

always @(negedge clk) if(rst_n)begin
 cycles=cycles+1;
 // Intentionally different, deterministic backpressure patterns.
 pixel_ready_old=((cycles%7)!=2 && (cycles%11)!=8);
 pixel_ready_new=((cycles%9)!=1 && (cycles%13)!=6);
end
always @(posedge clk) if(rst_n)begin
 if(pixel_valid_old&&pixel_ready_old)begin
  if(n_old>=256)$fatal(1,"Reference emitted extra pixel");
  saved_old[n_old]={px_old,py_old,col_old,z_old,in_bounds_old,last_old};
  n_old=n_old+1;
 end
 if(pixel_valid_new&&pixel_ready_new)begin
  if(n_new>=256)$fatal(1,"Stage15 emitted extra pixel");
  saved_new[n_new]={px_new,py_new,col_new,z_new,in_bounds_new,last_new};
  n_new=n_new+1;
 end
end

task run_tile;
 input integer tile_number;
 begin
  @(negedge clk);
  if(!idle_old||!idle_new)$fatal(1,"not idle before tile");
  neon_enable=(tile_number!=0);
  neon_red_bias=(tile_number*7+1)%32;
  neon_green_bias=(tile_number*13+2)%64;
  neon_blue_bias=(tile_number*11+3)%32;
  tile_x=tile_number[5:0];tile_y=(tile_number+1);
  begin_valid=1;
  @(negedge clk);
  begin_valid=0;
  wait(finish_ready_old && finish_ready_new);
  @(negedge clk);
  // Fill full 256-color/Z tile with deterministic pseudorandom values.
  // Both RTL instances are READY after clear and idle of geometry.
  for(i=0;i<256;i=i+1)begin
   seed=seed ^ (seed<<13);
   seed=seed ^ (seed>>17);
   seed=seed ^ (seed<<5);
   color=seed[15:0];
   depth=seed[31:16];
   older.colmem[i]=color;improved.colmem[i]=color;
   older.zmem[i]=depth;improved.zmem[i]=depth;
  end
  n_old=0;n_new=0;
  finish_valid=1;
  @(negedge clk);
  finish_valid=0;
  wait(n_old==256 && n_new==256);
  @(negedge clk);
  for(i=0;i<256;i=i+1)begin
   if(saved_old[i]!==saved_new[i])begin
    $display("Mismatch tile=%0d idx=%0d old=%h new=%h",tile_number,i,saved_old[i],saved_new[i]);
    $fatal(1,"Stage15 pixel transaction mismatch");
   end
  end
  if(!idle_old||!idle_new)$fatal(1,"not idle after last pixel");
  tests=tests+256;
  $display("PASS tile=%0d neon=%0d packets=%0d",tile_number,neon_enable,tests);
 end
endtask
initial begin
 #42;rst_n=1;
 run_tile(0);
 run_tile(1);
 run_tile(2);
 run_tile(3);
 $display("PASS Stage15 vs Stage14S transaction-by-transaction: %0d pixels, stalls, both banks",tests);
 $finish;
end
initial begin
 #500000;
 $fatal(1,"Stage15 differential simulation timeout old=%0d new=%0d",n_old,n_new);
end
endmodule
