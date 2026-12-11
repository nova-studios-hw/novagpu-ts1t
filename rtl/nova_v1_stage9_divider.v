`timescale 1ns/1ps
// Stage9: signed restoring divider, one quotient bit per clock.
// Pure RTL, no synthesizable '/' or '%' and no vendor primitives.
// Truncates toward zero (Verilog signed division semantics). W >= 2.
// While out_valid and !out_ready, quotient and divide_by_zero stay stable.
// Valid/ready requests are accepted only in IDLE. Latency W clocks.
module nova_v1_stage9_divider #(parameter W=128)(
 input wire clk,rst_n,
 input wire in_valid,output wire in_ready,
 input wire signed [W-1:0] numerator,denominator,
 output wire out_valid,input wire out_ready,
 output reg signed [W-1:0] quotient,
 output reg divide_by_zero
);
 localparam IDLE=0,RUN=1,RESP=2,PREP=3,SIGN_RESULT=4;
 localparam CW=$clog2(W+1);
 reg [2:0] state;
 reg signed [W-1:0] num_q,den_q;
 reg [CW-1:0] left;
 reg [W-1:0] dividend,divisor,partial_q;
 reg [W:0] remainder;
 reg negative;
 wire [W:0] trial={remainder[W-1:0],dividend[W-1]};
 wire subtract_ok=trial>={1'b0,divisor};
 wire [W:0] remainder_next=subtract_ok?(trial-{1'b0,divisor}):trial;
 wire [W-1:0] quotient_next={partial_q[W-2:0],subtract_ok};
 assign in_ready=rst_n&&(state==IDLE);
 assign out_valid=rst_n&&(state==RESP);
 always @(posedge clk)begin
  if(!rst_n)begin
    state<=IDLE;left<=0;dividend<=0;divisor<=0;
    partial_q<=0;remainder<=0;negative<=0;
    quotient<=0;divide_by_zero<=0;
  end else case(state)
   IDLE:if(in_valid&&in_ready)begin
     num_q<=numerator;den_q<=denominator;state<=PREP;
   end
   PREP:begin
     divide_by_zero<=den_q==0;
     if(den_q==0)begin quotient<=0;state<=RESP;end
     else begin
       negative<=num_q[W-1]^den_q[W-1];
       dividend<=num_q[W-1]?(~num_q+1'b1):num_q;
       divisor<=den_q[W-1]?(~den_q+1'b1):den_q;
       partial_q<=0;remainder<=0;left<=W;state<=RUN;
     end
   end
   RUN:begin
     remainder<=remainder_next;
     partial_q<=quotient_next;
     dividend<={dividend[W-2:0],1'b0};
     left<=left-1'b1;
     if(left==1)begin
       state<=SIGN_RESULT;
     end
   end
   SIGN_RESULT:begin quotient<=negative?(-$signed(partial_q)):$signed(partial_q);state<=RESP;end
   RESP:if(out_ready)state<=IDLE;
   default:state<=IDLE;
  endcase
 end
endmodule
