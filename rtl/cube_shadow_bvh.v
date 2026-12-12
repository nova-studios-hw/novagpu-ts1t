`timescale 1ns/1ps
module cube_shadow_bvh #(
 parameter PRECOMPUTED_BOUNDS=0
)(input wire clk,clear,load,input wire [3:0] triangle,
 input wire [143:0] vertices,
 // Used only when PRECOMPUTED_BOUNDS==1; default preserves original behavior.
 input wire signed [16:0] pre_lo,pre_hi,
 input wire signed [15:0] ox,oz, output wire candidate);
 // For D=(1,3,-1), X+Z is invariant. The bounds of each leaf
 // enclose all its triangles in this projection, including boundary hits.
 function signed [16:0] project(input [47:0] v);
  project=$signed(v[15:0])+$signed(v[47:32]);
 endfunction
 wire signed [16:0] a=project(vertices[47:0]), b=project(vertices[95:48]), c=project(vertices[143:96]);
 wire signed [16:0] lo_ab=a<b?a:b, hi_ab=a>b?a:b;
 wire signed [16:0] lo=PRECOMPUTED_BOUNDS ? pre_lo : (lo_ab<c?lo_ab:c);
 wire signed [16:0] hi=PRECOMPUTED_BOUNDS ? pre_hi : (hi_ab>c?hi_ab:c);
 wire leaf=triangle>=6;
 reg signed [16:0] lower[0:1],upper[0:1];
 reg [1:0] live;
 always @(posedge clk)begin
  if(clear)live<=0;
  else if(load)begin
   if(!live[leaf] || lo<lower[leaf])lower[leaf]<=lo;
   if(!live[leaf] || hi>upper[leaf])upper[leaf]<=hi;
   live[leaf]<=1;
  end
 end
 wire signed [16:0] key=ox+oz;
 assign candidate=(live[0] && key>=lower[0] && key<=upper[0]) ||
                  (live[1] && key>=lower[1] && key<=upper[1]);
endmodule
