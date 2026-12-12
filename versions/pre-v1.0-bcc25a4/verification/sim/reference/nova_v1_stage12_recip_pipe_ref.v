`timescale 1ns/1ps
// Stage10: one reciprocal per clock (after filling the pipeline), not one
// restoring division per UV coordinate. Unsigned positive 64-bit denominator.
// Normalize to Q2.30 in [1,2). r0 = 1.5 - d/2, then 3 Newton steps:
// r <- r * (2-d*r).  Each Newton step is split into TWO registered
// multiply stages; no variable / or % operators in this datapath.
// The reciprocal is Q2.30 of the normalized mantissa. Together with
// denominator_msb it represents 1/D; consumer must apply exponent scaling.
// Zero input produces zero reciprocal and out_zero=1.
// Stall holds all seven stages and their sidebands, preserving ready/valid.
module nova_v1_stage12_recip_pipe_ref #(parameter SIDE_W=300)(
 input wire clk,rst_n,
 input wire in_valid,output wire in_ready,
 input wire [63:0] in_denominator,input wire [SIDE_W-1:0] in_side,
 output wire out_valid,input wire out_ready,
 output wire [31:0] out_recip_q30,output wire [6:0] out_den_msb,
 output wire out_zero,output wire [SIDE_W-1:0] out_side
);
 function [6:0] msb64;
  input [63:0] v;
  integer j;
  begin
   msb64=0;
   for(j=0;j<64;j=j+1)if(v[j])msb64=j;
  end
 endfunction
 function [31:0] norm64;
  input [63:0] v;
  input [6:0] pos;
  reg [63:0] shifted;
  begin
   if(pos>=7'd30)shifted=v>>(pos-7'd30);
   else shifted=v<<(7'd30-pos);
   norm64=shifted[31:0];
  end
 endfunction
 wire [6:0] msb_in=msb64(in_denominator);
 wire [31:0] den_in=norm64(in_denominator,msb_in);
 wire zero_in=(in_denominator==64'd0);
 reg [6:0] vld;
 reg [31:0] d[0:6],r[0:6];
 reg [63:0] multiply[0:6];
 reg [6:0] msb_q[0:6];
 reg zero_q[0:6];
 reg [SIDE_W-1:0] payload[0:6];
 wire advance=!vld[6]||out_ready;
 assign in_ready=rst_n&&advance;
 assign out_valid=rst_n&&vld[6];
 assign out_recip_q30=r[6];
 assign out_den_msb=msb_q[6];
 assign out_zero=zero_q[6];
 assign out_side=payload[6];
 // Fixed-point correction uses an explicit 65-bit intermediate.
 function [31:0] nr_correct;
  input [31:0] r_prior;
  input [63:0] dr_product;
  reg [32:0] correction;
  reg [64:0] corrected;
  begin
   correction=33'd2147483648 - {1'b0,dr_product[61:30]};
   corrected=r_prior*correction;
   nr_correct=corrected>>30;
  end
 endfunction
 integer k;
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin
   vld<=0;
   for(k=0;k<7;k=k+1)begin
    d[k]<=0;r[k]<=0;multiply[k]<=0;
    msb_q[k]<=0;zero_q[k]<=0;payload[k]<=0;
   end
  end else if(advance)begin
   vld<={vld[5:0],in_valid};
   d[0]<=den_in;
   r[0]<=zero_in?32'd0:(32'h60000000-(den_in>>1));
   multiply[0]<=0;
   msb_q[0]<=msb_in;
   zero_q[0]<=zero_in;
   payload[0]<=in_side;
   for(k=1;k<7;k=k+1)begin
    d[k]<=d[k-1];
    msb_q[k]<=msb_q[k-1];
    zero_q[k]<=zero_q[k-1];
    payload[k]<=payload[k-1];
   end
   // 3x two-stage, 32x32 multiply each pipeline stage.
   r[1]<=r[0];multiply[1]<=d[0]*r[0];
   r[2]<=nr_correct(r[1],multiply[1]);multiply[2]<=0;
   r[3]<=r[2];multiply[3]<=d[2]*r[2];
   r[4]<=nr_correct(r[3],multiply[3]);multiply[4]<=0;
   r[5]<=r[4];multiply[5]<=d[4]*r[4];
   r[6]<=nr_correct(r[5],multiply[5]);multiply[6]<=0;
  end
 end
endmodule
