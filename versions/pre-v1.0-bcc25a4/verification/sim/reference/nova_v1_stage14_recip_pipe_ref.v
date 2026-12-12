`timescale 1ns/1ps
// NOVAGPU TS1T ETAPA13: 12 registered phases, 1 input per clock throughput.
// Same 3 Newton-Raphson updates as Stage12; only retimed operations.
// Stage A0 leading-one detector, A1 normalization, A2 seed,
// A3 MUL, A4 correction, A5 MUL, A6 MUL, A7 correction,
// A8 MUL, A9 MUL, A10 correction, A11 MUL.
// No SDC multicycle or false-path waivers: every DSP path is checked.
module nova_v1_stage10_recip_pipe_ref_stage14 #(parameter SIDE_W=300)(
 input wire clk,rst_n,
 input wire in_valid,output wire in_ready,
 input wire [63:0] in_denominator,input wire [SIDE_W-1:0] in_side,
 output wire out_valid,input wire out_ready,
 output wire [31:0] out_recip_q30,output wire [6:0] out_den_msb,
 output wire out_zero,output wire [SIDE_W-1:0] out_side
);
 // Balanced 6-step leading-one network vs a 64-iteration priority chain.
 function [6:0] msb64;
  input [63:0] V;
  reg [2:0] byte_idx,bit_idx;
  reg [7:0] selected;
  begin
   byte_idx[2]=|V[63:32];
   byte_idx[1]=byte_idx[2]?(|V[63:48]):(|V[31:16]);
   case(byte_idx[2:1])
    2'd0:byte_idx[0]=|V[15:8];
    2'd1:byte_idx[0]=|V[31:24];
    2'd2:byte_idx[0]=|V[47:40];
    default:byte_idx[0]=|V[63:56];
   endcase
   case(byte_idx)
    3'd0:selected=V[7:0];
    3'd1:selected=V[15:8];
    3'd2:selected=V[23:16];
    3'd3:selected=V[31:24];
    3'd4:selected=V[39:32];
    3'd5:selected=V[47:40];
    3'd6:selected=V[55:48];
    default:selected=V[63:56];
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
 reg [11:0] vld;
 reg [63:0] den_raw0;
 reg [31:0] den_normalized1;
 reg [31:0] d[0:11],r[0:11];
 reg [63:0] product3,product6,product9;
 reg [32:0] correction4,correction7,correction10;
 reg [6:0] msb_q[0:11];
 reg zero_q[0:11];
 reg [SIDE_W-1:0] payload[0:11];
 wire [64:0] p5=r[4]*correction4;
 wire [64:0] p8=r[7]*correction7;
 wire [64:0] p11=r[10]*correction10;
 wire advance=!vld[11]||out_ready;
 assign in_ready=rst_n&&advance;
 assign out_valid=rst_n&&vld[11];
 assign out_recip_q30=r[11];
 assign out_den_msb=msb_q[11];
 assign out_zero=zero_q[11];
 assign out_side=payload[11];
 integer k;
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin
   vld<=0;den_raw0<=0;den_normalized1<=0;
   product3<=0;product6<=0;product9<=0;
   correction4<=0;correction7<=0;correction10<=0;
   for(k=0;k<12;k=k+1)begin
    d[k]<=0;r[k]<=0;msb_q[k]<=0;zero_q[k]<=0;payload[k]<=0;
   end
  end else if(advance)begin
   vld<={vld[10:0],in_valid};
   den_raw0<=in_denominator;
   msb_q[0]<=msb64(in_denominator);
   zero_q[0]<=(in_denominator==0);
   payload[0]<=in_side;
   for(k=1;k<12;k=k+1)begin
    msb_q[k]<=msb_q[k-1];
    zero_q[k]<=zero_q[k-1];
    payload[k]<=payload[k-1];
   end
   // First normalize, then seed the Newton reciprocal in separate cycles.
   den_normalized1<=norm64(den_raw0,msb_q[0]);
   d[2]<=den_normalized1;
   r[2]<=zero_q[1]?32'd0:(32'h60000000-(den_normalized1>>1));
   for(k=3;k<12;k=k+1)d[k]<=d[k-1];
   // 3 Newton steps, each separated into MUL -> SUB -> MUL cycles.
   r[3]<=r[2];product3<=d[2]*r[2];
   r[4]<=r[3];correction4<=33'd2147483648-{1'b0,product3[61:30]};
   r[5]<=p5[61:30];
   r[6]<=r[5];product6<=d[5]*r[5];
   r[7]<=r[6];correction7<=33'd2147483648-{1'b0,product6[61:30]};
   r[8]<=p8[61:30];
   r[9]<=r[8];product9<=d[8]*r[8];
   r[10]<=r[9];correction10<=33'd2147483648-{1'b0,product9[61:30]};
   r[11]<=p11[61:30];
  end
 end
endmodule
