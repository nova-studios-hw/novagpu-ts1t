`timescale 1ns/1ps
module tb_stage13r_hclip_differential;
 reg clk=0;
 always #5 clk=~clk;
 reg rst_n=0,in_valid=0;
 reg [575:0] in_vertices=0;
 wire old_ready,new_ready,old_tv,new_tv,old_last,new_last;
 wire [575:0] old_tri,new_tri;
 wire old_dv,new_dv,old_err,new_err;
 wire [3:0] old_poly,new_poly;
 reg [575:0] old_out[0:15],new_out[0:15];
 reg old_last_out[0:15],new_last_out[0:15];
 integer old_count,new_count,done_old,done_new,cycles,test_count;
 reg [3:0] poly_old_sample,poly_new_sample;
 reg err_old_sample,err_new_sample;

 nova_v1_stage8_hclip_stage13_ref dut_old(
  .clk(clk),.rst_n(rst_n),.in_valid(in_valid),.in_ready(old_ready),
  .in_vertices(in_vertices),.tri_valid(old_tv),.tri_ready(1'b1),
  .tri_vertices(old_tri),.tri_last(old_last),
  .done_valid(old_dv),.done_ready(1'b1),
  .clip_error(old_err),.polygon_count(old_poly));
 nova_v1_stage8_hclip dut_new(
  .clk(clk),.rst_n(rst_n),.in_valid(in_valid),.in_ready(new_ready),
  .in_vertices(in_vertices),.tri_valid(new_tv),.tri_ready(1'b1),
  .tri_vertices(new_tri),.tri_last(new_last),
  .done_valid(new_dv),.done_ready(1'b1),
  .clip_error(new_err),.polygon_count(new_poly));

 function [191:0] vertex;
  input integer x,y,z,w,u,v;
  begin vertex={v[31:0],u[31:0],w[31:0],z[31:0],y[31:0],x[31:0]}; end
 endfunction

 task run_triangle;
  input [575:0] t;
  integer i;
  begin
   while(!(old_ready&&new_ready)) @(negedge clk);
   in_vertices=t; in_valid=1;
   @(negedge clk);
   in_valid=0;
   old_count=0;new_count=0;done_old=0;done_new=0;
   poly_old_sample=0;poly_new_sample=0;
   err_old_sample=0;err_new_sample=0;
   cycles=0;
   while(!(done_old&&done_new) && cycles<45000)begin
    @(negedge clk);
    cycles=cycles+1;
    if(old_tv)begin
     if(old_count>=16)$fatal(1,"Old clipper emitted too many triangles");
     old_out[old_count]=old_tri;old_last_out[old_count]=old_last;
     old_count=old_count+1;
    end
    if(new_tv)begin
     if(new_count>=16)$fatal(1,"New clipper emitted too many triangles");
     new_out[new_count]=new_tri;new_last_out[new_count]=new_last;
     new_count=new_count+1;
    end
    if(old_dv)begin
     done_old=1;poly_old_sample=old_poly;err_old_sample=old_err;
    end
    if(new_dv)begin
     done_new=1;poly_new_sample=new_poly;err_new_sample=new_err;
    end
   end
   if(!(done_old&&done_new))$fatal(1,"Timeout: old=%0d new=%0d",done_old,done_new);
   if(old_count!==new_count)$fatal(1,"Triangle count mismatch old=%0d new=%0d",old_count,new_count);
   if(poly_old_sample!==poly_new_sample)$fatal(1,"Polygon count mismatch");
   if(err_old_sample!==err_new_sample)$fatal(1,"clip_error mismatch");
   for(i=0;i<old_count;i=i+1)begin
    if(old_out[i]!==new_out[i])$fatal(1,"Vertex mismatch test %0d triangle %0d",test_count,i);
    if(old_last_out[i]!==new_last_out[i])$fatal(1,"last mismatch test %0d triangle %0d",test_count,i);
   end
   test_count=test_count+1;
  end
 endtask
 integer n,x0,x1,x2,y0,y1,y2,z0,z1,z2,w0,w1,w2;
 initial begin
  test_count=0;
  repeat(5) @(negedge clk);
  rst_n=1;
  run_triangle({vertex(-32768,32768,0,65536,32768,65536),
                vertex(32768,-32768,0,65536,0,65536),
                vertex(0,32768,0,65536,0,0)});
  run_triangle({vertex(-140000,-25000,0,65536,65536,0),
                vertex(25000,80000,0,65536,0,65536),
                vertex(30000,-30000,0,65536,0,0)});
  run_triangle({vertex(-145000,-130000,0,65536,65536,0),
                vertex(120000,125000,0,65536,0,65536),
                vertex(40000,-40000,0,65536,0,0)});
  run_triangle({vertex(-230000,5000,0,65536,65536,0),
                vertex(-240000,6000,0,65536,0,65536),
                vertex(-210000,-4000,0,65536,0,0)});
  for(n=0;n<32;n=n+1)begin
    x0=($random%280000); x1=($random%280000); x2=($random%280000);
    y0=($random%280000); y1=($random%280000); y2=($random%280000);
    z0=($random%180000); z1=($random%180000); z2=($random%180000);
    w0=65536;w1=65536;w2=65536;
    run_triangle({vertex(x2,y2,z2,w2,n*455,64000-n*199),
                  vertex(x1,y1,z1,w1,n*1955,10000-n*37),
                  vertex(x0,y0,z0,w0,n*717,4000+n*301)});
  end
  $display("PASS: stage13r_hclip_differential %0d triangles",test_count);
  $finish;
 end
endmodule
