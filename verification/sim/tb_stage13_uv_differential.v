`timescale 1ns/1ps
// Compares Stage12 and Stage13 fragment values and ordering, even when
// each implementation is under independent output stalls and input waits.
module tb_stage13_uv_differential;
 reg clk=0;always #5 clk=~clk;
 reg rst_n=0,cfg_valid=0,enable_pixels=0;
 reg [423:0] triangle_payload=0;
 integer cycles=0,s_old=0,s_new=0,r_old=0,r_new=0,i;
 localparam N=48;
 wire cfg_old,cfg_new,pr_old,pr_new,pv_old,pv_new;
 wire [7:0] ix_old,ix_new;
 wire cov_old,cov_new,deg_old,deg_new;
 wire signed [31:0] u_old,v_old,u_new,v_new;
 wire [15:0] z_old,z_new;
 wire [3:0] tu_old,tv_old,tu_new,tv_new;
 wire ready_old=cycles%11!=4,ready_new=cycles%7!=3;
 wire valid_old=enable_pixels && s_old<N;
 wire valid_new=enable_pixels && s_new<N;
 wire [10:0] x_old=2+(s_old%10),x_new=2+(s_new%10);
 wire [9:0] y_old=2+(s_old/10),y_new=2+(s_new/10);
 reg [89:0] out_old[0:N-1],out_new[0:N-1];
 nova_v1_stage12_uv_pipe_ref original(
 .clk(clk),.rst_n(rst_n),.cfg_valid(cfg_valid),.cfg_ready(cfg_old),.cfg_triangle(triangle_payload),
 .pix_valid(valid_old),.pix_ready(pr_old),.pix_x(x_old),.pix_y(y_old),.pix_index(s_old),
 .result_valid(pv_old),.result_ready(ready_old),.result_index(ix_old),
 .result_covered(cov_old),.result_degenerate(deg_old),
 .result_u_q16(u_old),.result_v_q16(v_old),.result_z16(z_old),
 .result_tex_u(tu_old),.result_tex_v(tv_old));
 nova_v1_stage10_uv_pipe updated(
 .clk(clk),.rst_n(rst_n),.cfg_valid(cfg_valid),.cfg_ready(cfg_new),.cfg_triangle(triangle_payload),
 .pix_valid(valid_new),.pix_ready(pr_new),.pix_x(x_new),.pix_y(y_new),.pix_index(s_new),
 .result_valid(pv_new),.result_ready(ready_new),.result_index(ix_new),
 .result_covered(cov_new),.result_degenerate(deg_new),
 .result_u_q16(u_new),.result_v_q16(v_new),.result_z16(z_new),
 .result_tex_u(tu_new),.result_tex_v(tv_new));
 always @(posedge clk)if(rst_n)begin
  cycles<=cycles+1;
  if(valid_old&&pr_old)s_old<=s_old+1;
  if(valid_new&&pr_new)s_new<=s_new+1;
  if(pv_old&&ready_old)begin
   if(r_old>=N)$fatal(1,"old overflow");
   out_old[r_old]<={ix_old,cov_old,deg_old,u_old,v_old,z_old};r_old<=r_old+1;
  end
  if(pv_new&&ready_new)begin
   if(r_new>=N)$fatal(1,"new overflow");
   out_new[r_new]<={ix_new,cov_new,deg_new,u_new,v_new,z_new};r_new<=r_new+1;
  end
  if(r_old==N&&r_new==N)begin
   for(i=0;i<N;i=i+1)if(out_old[i]!==out_new[i])
    $fatal(1,"UV difference at %0d OLD=%h NEW=%h",i,out_old[i],out_new[i]);
   $display("PASS Stage13 UV/Z differential 48 pixels + ready stalls");$finish;
  end
  if(cycles>6000)$fatal(1,"watchdog old=%0d new=%0d",r_old,r_new);
 end
 initial begin
  triangle_payload[11:0]=0;triangle_payload[23:12]=0;
  triangle_payload[35:24]=12'd16;triangle_payload[47:36]=0;
  triangle_payload[59:48]=0;triangle_payload[71:60]=12'd16;
  triangle_payload[72+:16]=100;triangle_payload[88+:16]=400;triangle_payload[104+:16]=200;
  triangle_payload[120+:32]=0;triangle_payload[152+:32]=0;triangle_payload[184+:32]=65536;
  triangle_payload[216+:32]=65536;triangle_payload[248+:32]=0;triangle_payload[280+:32]=65536;
  triangle_payload[312+:32]=0;triangle_payload[344+:32]=65536;triangle_payload[376+:32]=65536;
  triangle_payload[423:408]=16'hffff;
  repeat(6)@(negedge clk);rst_n=1;
  @(negedge clk);
  if(!cfg_old||!cfg_new)$fatal(1,"config not ready");
  cfg_valid=1;
  @(negedge clk);cfg_valid=0;enable_pixels=1;
 end
endmodule
