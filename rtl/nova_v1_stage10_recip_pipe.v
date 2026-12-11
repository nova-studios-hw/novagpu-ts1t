`timescale 1ns/1ps
// NovaGPU TS1T Stage14R: 30-phase, 1 transaction/clock reciprocal.
// Targeted response to 117 negative setup paths in Stage14 (Cyclone 10 LP).
// Each 32x33 Newton product is built from four independent 16x16/16x17
// products, followed by THREE distinct, registered accumulation stages.
// The result is the exact 32-bit slice [61:30] of the unsigned 65-bit
// product. No change in precision, seed, iteration count or arithmetic.
// Boundaries are marked dont_retime on the arithmetic pipeline so the
// Quartus physical optimizer does not collapse the intended DSP cut points.
// No false paths, multicycle exceptions or clock changes are used.
module nova_v1_stage10_recip_pipe #(parameter SIDE_W=300)(
 input wire clk,rst_n,
 input wire in_valid,output wire in_ready,
 input wire [63:0] in_denominator,input wire [SIDE_W-1:0] in_side,
 output wire out_valid,input wire out_ready,
 output wire [31:0] out_recip_q30,output wire [6:0] out_den_msb,
 output wire out_zero,output wire [SIDE_W-1:0] out_side
);
 function [6:0] msb64;
  input [63:0] v;
  reg [2:0] byte_idx,bit_idx;
  reg [7:0] selected;
  begin
   byte_idx[2]=|v[63:32];
   byte_idx[1]=byte_idx[2]?(|v[63:48]):(|v[31:16]);
   case(byte_idx[2:1])
    2'd0:byte_idx[0]=|v[15:8];
    2'd1:byte_idx[0]=|v[31:24];
    2'd2:byte_idx[0]=|v[47:40];
    default:byte_idx[0]=|v[63:56];
   endcase
   case(byte_idx)
    3'd0:selected=v[7:0];
    3'd1:selected=v[15:8];
    3'd2:selected=v[23:16];
    3'd3:selected=v[31:24];
    3'd4:selected=v[39:32];
    3'd5:selected=v[47:40];
    3'd6:selected=v[55:48];
    default:selected=v[63:56];
   endcase
   bit_idx[2]=|selected[7:4];
   bit_idx[1]=bit_idx[2]?(|selected[7:6]):(|selected[3:2]);
   bit_idx[0]=selected[{bit_idx[2:1],1'b1}];
   msb64={1'b0,byte_idx,bit_idx};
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

 localparam PIPE_LAST=29;
 reg [PIPE_LAST:0] vld;
 reg [63:0] den_raw0;
 reg [31:0] den_normalized1;
 reg [31:0] d[2:20];
 reg [31:0] r_seed[2:7];
 reg [31:0] r1_hold[12:16],r2_hold[21:25];
 reg [32:0] correction1,correction2,correction3;
 reg [6:0] msb_q[0:PIPE_LAST];
 reg zero_q[0:PIPE_LAST];
 reg [SIDE_W-1:0] payload[0:PIPE_LAST];

 // Six identical fixed-function multipliers, each with four physical
 // register boundaries.  Even the 33rd correction bit is retained.
 (* dont_retime *) reg [31:0] mul_q30[0:5];
 wire [31:0] mul_x[0:5];
 wire [32:0] mul_y[0:5];
 assign mul_x[0]=d[2];        assign mul_y[0]={1'b0,r_seed[2]};
 assign mul_x[1]=r_seed[7];   assign mul_y[1]=correction1;
 assign mul_x[2]=d[11];       assign mul_y[2]={1'b0,mul_q30[1]};
 assign mul_x[3]=r1_hold[16]; assign mul_y[3]=correction2;
 assign mul_x[4]=d[20];       assign mul_y[4]={1'b0,mul_q30[3]};
 assign mul_x[5]=r2_hold[25]; assign mul_y[5]=correction3;

 // First stage: 16x16, 16x17, 16x16, 16x17 products (no carry addition).
 (* dont_retime *) reg [31:0] p_ll[0:5];
 (* dont_retime *) reg [32:0] p_lh[0:5];
 (* dont_retime *) reg [31:0] p_hl[0:5];
 (* dont_retime *) reg [32:0] p_hh[0:5];
 // Second stage: one cross product addition, low and high parts delayed.
 (* dont_retime *) reg [33:0] cross_sum[0:5];
 (* dont_retime *) reg [31:0] low1[0:5];
 (* dont_retime *) reg [32:0] high1[0:5];
 // Third stage: fold in the high 16 bits of the low product.
 (* dont_retime *) reg [33:0] mid_sum[0:5];
 (* dont_retime *) reg [15:0] low2[0:5];
 (* dont_retime *) reg [32:0] high2[0:5];
 // Fourth stage: the high 32 bits of the product shifted right by 30.
 wire [32:0] high_acc[0:5];
 genvar g;
 generate for(g=0;g<6;g=g+1) begin: MUL_Q30
   assign high_acc[g]=high2[g]+{15'd0,mid_sum[g][33:16]};
 end endgenerate

 wire advance=!vld[PIPE_LAST]||out_ready;
 assign in_ready=rst_n&&advance;
 assign out_valid=rst_n&&vld[PIPE_LAST];
 assign out_recip_q30=mul_q30[5];
 assign out_den_msb=msb_q[PIPE_LAST];
 assign out_zero=zero_q[PIPE_LAST];
 assign out_side=payload[PIPE_LAST];
 integer k;
 integer j;
 always @(posedge clk or negedge rst_n) begin
  if(!rst_n)begin
   vld<=0;
   den_raw0<=0;
   den_normalized1<=0;
   correction1<=0;correction2<=0;correction3<=0;
   for(k=2;k<=20;k=k+1)d[k]<=0;
   for(k=2;k<=7;k=k+1)r_seed[k]<=0;
   for(k=12;k<=16;k=k+1)r1_hold[k]<=0;
   for(k=21;k<=25;k=k+1)r2_hold[k]<=0;
   for(k=0;k<=PIPE_LAST;k=k+1)begin
    msb_q[k]<=0;zero_q[k]<=0;payload[k]<=0;
   end
   for(j=0;j<6;j=j+1)begin
    p_ll[j]<=0;p_lh[j]<=0;p_hl[j]<=0;p_hh[j]<=0;
    cross_sum[j]<=0;low1[j]<=0;high1[j]<=0;
    mid_sum[j]<=0;high2[j]<=0;mul_q30[j]<=0;
   end
  end else if(advance)begin
   vld<={vld[PIPE_LAST-1:0],in_valid};
   den_raw0<=in_denominator;
   msb_q[0]<=msb64(in_denominator);
   zero_q[0]<=(in_denominator==0);
   payload[0]<=in_side;
   for(k=1;k<=PIPE_LAST;k=k+1)begin
    msb_q[k]<=msb_q[k-1];
    zero_q[k]<=zero_q[k-1];
    payload[k]<=payload[k-1];
   end
   // Input MSB and normalization are distinct timing stages.
   den_normalized1<=norm64(den_raw0,msb_q[0]);
   d[2]<=den_normalized1;
   r_seed[2]<=zero_q[1]?32'd0:(32'h60000000-(den_normalized1>>1));
   for(k=3;k<=20;k=k+1)d[k]<=d[k-1];
   for(k=3;k<=7;k=k+1)r_seed[k]<=r_seed[k-1];

   // Newton #1: product d*r ends at stage 6, correction at 7,
   // new reciprocal ends at stage 11.
   correction1<=33'd2147483648-{1'b0,mul_q30[0]};
   r1_hold[12]<=mul_q30[1];
   for(k=13;k<=16;k=k+1)r1_hold[k]<=r1_hold[k-1];
   // Newton #2: product ends at 15, correction at 16,
   // reciprocal ends at 20.
   correction2<=33'd2147483648-{1'b0,mul_q30[2]};
   r2_hold[21]<=mul_q30[3];
   for(k=22;k<=25;k=k+1)r2_hold[k]<=r2_hold[k-1];
   // Newton #3: product ends at 24, correction at 25,
   // final 32-bit reciprocal ends at stage 29.
   correction3<=33'd2147483648-{1'b0,mul_q30[4]};

   for(j=0;j<6;j=j+1)begin
    p_ll[j]<=mul_x[j][15:0]*mul_y[j][15:0];
    p_lh[j]<=mul_x[j][15:0]*mul_y[j][32:16];
    p_hl[j]<=mul_x[j][31:16]*mul_y[j][15:0];
    p_hh[j]<=mul_x[j][31:16]*mul_y[j][32:16];
    cross_sum[j]<={1'b0,p_lh[j]}+{2'b0,p_hl[j]};
    low1[j]<=p_ll[j];
    high1[j]<=p_hh[j];
    mid_sum[j]<=cross_sum[j]+{18'd0,low1[j][31:16]};
    high2[j]<=high1[j];
    // Bits 61:30 = high_acc[29:0] ++ mid_sum[15:14].
    // lower low2 bits do not affect this slice.
    mul_q30[j]<={high_acc[j][29:0],mid_sum[j][15:14]};
   end
  end
 end
endmodule
