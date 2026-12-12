`timescale 1ns/1ps
// Executable with Icarus (not executed in packaging environment).
// Checks the new prep register against the original direct ROM view at EVERY
// TTU load handshake; also checks BOTH BVH leaf extrema after all 12 beats.
module tb_stage16_shadow_load;
 reg clk=0,rst=0;
 always #5 clk=~clk;
 lane dut(.clk(clk),.reset_n(rst),.enable_in(3'd0),.vs_in(1'b0),
  .hs_in(1'b0),.de_in(1'b0),.r_in(8'd0),.g_in(8'd0),.b_in(8'd0));
 integer cycles=0, loads=0, expected_tag=0;
 reg signed [16:0] low0,low1,high0,high1;
 reg [3:0] ind0,ind1,ind2;
 reg [143:0] expected_tri;
 reg signed [16:0] a,b,c,lo,hi;
 function [11:0] idx;
  input integer n;
  begin case(n)
   0:idx=12'h732;1:idx=12'h672;2:idx=12'h401;3:idx=12'h541;
   4:idx=12'h513;5:idx=12'h753;6:idx=12'h620;7:idx=12'h460;
   8:idx=12'h576;9:idx=12'h456;10:idx=12'h310;11:idx=12'h230;
   default:idx=12'hxxx;
  endcase end
 endfunction
 function signed [16:0] project;
  input [47:0] v;
  begin project=$signed(v[15:0])+$signed(v[47:32]);end
 endfunction
 reg [11:0] k;
 always @(posedge clk) begin
  cycles=cycles+1;
  if(rst && dut.rst_n && dut.state==11) $fatal(1,"FAULT in shadow load");
  if(rst && dut.rst_n && dut.state==dut.LOAD && dut.load_ok)begin
   if(dut.tri_num !== expected_tag) $fatal(1,"wrong tag %d expected %d",dut.tri_num,expected_tag);
   k=idx(expected_tag);
   ind0=k[3:0];ind1=k[7:4];ind2=k[11:8];
   expected_tri={dut.pose[512+48*ind2+:48], dut.pose[512+48*ind1+:48], dut.pose[512+48*ind0+:48]};
   if(dut.shadow_tag_q !== expected_tag)
    $fatal(1,"shadow tag differs, tag=%d",expected_tag);
   if(dut.ray_tri_q !== expected_tri) $fatal(1,"triangle differs, tag=%d",expected_tag);
   a=project(expected_tri[47:0]);b=project(expected_tri[95:48]);c=project(expected_tri[143:96]);
   lo=a<b?a:b;if(c<lo)lo=c;
   hi=a>b?a:b;if(c>hi)hi=c;
   if(dut.shadow_lo_q !== lo || dut.shadow_hi_q !== hi)
    $fatal(1,"precomputed extrema mismatch at triangle %d", expected_tag);
   if(loads<6)begin if(loads==0||lo<low0)low0=lo;if(loads==0||hi>high0)high0=hi;end
   else begin if(loads==6||lo<low1)low1=lo;if(loads==6||hi>high1)high1=hi;end
   loads=loads+1;expected_tag=expected_tag+1;
  end
  if(cycles>10000)$fatal(1,"shadow load timeout state=%d loads=%d",dut.state,loads);
 end
 always @(negedge clk) if(loads==12)begin
  if(dut.bounds.lower[0] !== low0 || dut.bounds.upper[0] !== high0 ||
     dut.bounds.lower[1] !== low1 || dut.bounds.upper[1] !== high1)
   $fatal(1,"BVH bounds mismatch");
  $display("PASS shadow_preload: all 12 handshake triangles/indices and 2 BVH leaves correct");
  $finish;
 end
 initial begin repeat(5)@(negedge clk);rst=1;end
endmodule
