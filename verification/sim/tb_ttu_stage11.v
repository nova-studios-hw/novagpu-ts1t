`timescale 1ns/1ps
// Stage11 differential test: compare exact outputs against the frozen Stage10
// TTU source for ray/triangle cases. No reference RTL is in synthesis project.
module tb_ttu_stage11;
 reg clk=0,rst_n=0;
 always #5 clk=~clk;
 reg clear_valid=0,load_valid=0,ray_valid=0,result_ready=0;
 reg [2:0] load_index=0;
 reg [143:0] load_vertices=0;
 reg signed [15:0] origin_x=0,origin_y=0,origin_z=0;
 reg signed [15:0] dir_x=0,dir_y=0,dir_z=0;
 reg [15:0] max_t=0;
 wire clear_ready_new,load_ready_new,ray_ready_new,result_valid_new;
 wire clear_ready_old,load_ready_old,ray_ready_old,result_valid_old;
 wire hit_new,hit_old,error_new,error_old;
 wire [2:0] index_new,index_old;
 wire [63:0] tnum_new,tden_new,tnum_old,tden_old;
 wire [15:0] count_new,count_old;
 wire [31:0] tested_new,tested_old;
 nova_v1_ttu_scene_compact #(.NTRI(8)) dut(
  .clk(clk),.rst_n(rst_n),.clear_valid(clear_valid),.clear_ready(clear_ready_new),
  .load_valid(load_valid),.load_ready(load_ready_new),
  .load_index(load_index),.load_vertices(load_vertices),
  .ray_valid(ray_valid),.ray_ready(ray_ready_new),
  .origin_x(origin_x),.origin_y(origin_y),.origin_z(origin_z),
  .dir_x(dir_x),.dir_y(dir_y),.dir_z(dir_z),.max_t(max_t),
  .result_valid(result_valid_new),.result_ready(result_ready),
  .result_hit(hit_new),.result_index(index_new),
  .result_t_num(tnum_new),.result_t_den(tden_new),
  .result_error(error_new),.scene_count(count_new),
  .triangles_tested(tested_new)
 );
 nova_v1_ttu_scene_compact_reference #(.NTRI(8)) golden(
  .clk(clk),.rst_n(rst_n),.clear_valid(clear_valid),.clear_ready(clear_ready_old),
  .load_valid(load_valid),.load_ready(load_ready_old),
  .load_index(load_index),.load_vertices(load_vertices),
  .ray_valid(ray_valid),.ray_ready(ray_ready_old),
  .origin_x(origin_x),.origin_y(origin_y),.origin_z(origin_z),
  .dir_x(dir_x),.dir_y(dir_y),.dir_z(dir_z),.max_t(max_t),
  .result_valid(result_valid_old),.result_ready(result_ready),
  .result_hit(hit_old),.result_index(index_old),
  .result_t_num(tnum_old),.result_t_den(tden_old),
  .result_error(error_old),.scene_count(count_old),
  .triangles_tested(tested_old)
 );
 task clear_scene;
  begin
   @(negedge clk);
   if(!clear_ready_new||!clear_ready_old)$fatal(1,"clear not ready");
   clear_valid=1;
   @(negedge clk);clear_valid=0;
   if(count_new!==0||count_old!==0)$fatal(1,"clear failed");
  end
 endtask
 task load_tri(input [2:0] slot,
   input signed [15:0] ax,ay,az,bx,by,bz,cx,cy,cz);
  begin
   @(negedge clk);
   if(!load_ready_new||!load_ready_old)$fatal(1,"load not ready");
   load_index=slot;
   load_vertices={cz,cy,cx,bz,by,bx,az,ay,ax};load_valid=1;
   @(negedge clk);load_valid=0;
  end
 endtask
 integer cases=0;
 integer i;
 task query(input signed [15:0] ox,oy,oz,dx,dy,dz,
            input [15:0] mt,input [1:0] exp_hit,input exp_err,
            input [2:0] exp_index);
  integer cycles;
  begin
   @(negedge clk);
   if(!ray_ready_new||!ray_ready_old)$fatal(1,"ray not ready");
   origin_x=ox;origin_y=oy;origin_z=oz;
   dir_x=dx;dir_y=dy;dir_z=dz;max_t=mt;ray_valid=1;
   @(negedge clk);ray_valid=0;
   cycles=0;
   begin: wait_both
    forever begin
     @(negedge clk);
     if(result_valid_new&&result_valid_old)disable wait_both;
     cycles=cycles+1;
     if(cycles>25000)$fatal(1,"TTU timeout after %0d cycles",cycles);
    end
   end
   if({hit_new,error_new,index_new,tnum_new,tden_new,count_new,tested_new} !==
      {hit_old,error_old,index_old,tnum_old,tden_old,count_old,tested_old})begin
    $display("NEW hit=%b err=%b idx=%0d t=%0d/%0d tested=%0d",hit_new,error_new,index_new,tnum_new,tden_new,tested_new);
    $display("OLD hit=%b err=%b idx=%0d t=%0d/%0d tested=%0d",hit_old,error_old,index_old,tnum_old,tden_old,tested_old);
    $fatal(1,"Stage11 differential mismatch case %0d",cases);
   end
   if(exp_hit!=2 && (hit_new!==exp_hit[0]||error_new!==exp_err||
      (exp_hit[0] && index_new!==exp_index)))
     $fatal(1,"Expected hit=%b error=%b index=%0d got %b %b %0d",
            exp_hit,exp_err,exp_index,hit_new,error_new,index_new);
   if(ray_ready_new||ray_ready_old)$fatal(1,"ready while holding result");
   result_ready=1;
   @(negedge clk);result_ready=0;
   cases=cases+1;
  end
 endtask
 initial begin
  repeat(8)@(negedge clk);rst_n=1;
  clear_scene();
  // Two coplanar XY triangles with positive and negative determinant.
  load_tri(3'd0,0,0,10,10,0,10,0,10,10);
  load_tri(3'd1,0,0,4,10,0,4,0,10,4);
  query(1,1,0,0,0,1,20,1,0,1);
  query(1,1,0,0,0,1,3,0,0,0);
  query(20,20,0,0,0,1,20,0,0,0);
  query(1,1,20,0,0,-1,30,1,0,0);
  query(1,1,0,0,0,0,20,0,1,0);
  // Replace the near triangle with reversed winding.
  load_tri(3'd1,0,0,4,0,10,4,10,0,4);
  query(1,1,0,0,0,1,20,1,0,1);
  // Distinct signed coordinates, degenerate triangle and empty scene.
  load_tri(3'd2,100,100,100,100,100,100,100,100,100);
  query(1,1,0,0,0,1,20,1,0,1);
  clear_scene();
  query(1,1,0,0,0,1,20,0,0,0);
  // Reload and compare 50 pseudo-random rays, including signed directions.
  load_tri(3'd0,-8,-8,4,8,-8,4,-8,8,4);
  load_tri(3'd1,-8,-8,10,8,-8,10,-8,8,10);
  for(i=0;i<50;i=i+1)
   query($random%27,$random%27,$random%27,
         $random%5,$random%5,($random%5)+1,
         16'd30,2,0,0); // 2 = compare to golden only
  $display("PASS Stage11 TTU exact differential: %0d scenarios",cases);
  $finish;
 end
endmodule
