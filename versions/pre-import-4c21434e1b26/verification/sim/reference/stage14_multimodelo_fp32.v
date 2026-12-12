`timescale 1ns/1ps
// NEON binary32 arithmetic engine. Synthesizable integer datapath, no real/shortreal.
// ADD and MUL, round-to-nearest ties-to-even; gradual underflow; canonical quiet NaN.
// Serial alignment/normalization trades latency for bounded area; not IEEE flags.
module neon_fp32_v076_ref14(
 input wire clk,rst_n,input wire in_valid,output wire in_ready,
 input wire multiply,input wire [31:0] a,b,
 output reg out_valid,input wire out_ready,output reg [31:0] result
);
 localparam IDLE=0,ALIGN=1,SUM=2,MUL=3,NORM=4,ROUND=5,RESP=6,MUL_CAPTURE=7,DECODE=8;
 reg [3:0] state;
 reg [31:0] a_q,b_q;reg multiply_q;
 reg [47:0] mag,aligned_operand;
 reg [23:0] ma,mb;
 reg signed [9:0] exponent;
 reg [7:0] shift_left;
 reg sign_out,subtract;
 wire a_nan=(&a_q[30:23])&&(|a_q[22:0]);
 wire b_nan=(&b_q[30:23])&&(|b_q[22:0]);
 wire a_inf=(&a_q[30:23])&&!(|a_q[22:0]);
 wire b_inf=(&b_q[30:23])&&!(|b_q[22:0]);
 wire a_zero=!(|a_q[30:0]),b_zero=!(|b_q[30:0]);
 wire [7:0] ea=a_q[30:23]==0?8'd1:a_q[30:23];
 wire [7:0] eb=b_q[30:23]==0?8'd1:b_q[30:23];
 wire [23:0] sa={a_q[30:23]!=0,a_q[22:0]},sb={b_q[30:23]!=0,b_q[22:0]};
 wire a_big=a_q[30:0]>=b_q[30:0];
 wire [7:0] diff=a_big?ea-eb:eb-ea;
 wire [47:0] large_in={1'b0,(a_big?sa:sb),23'd0};
 wire [47:0] small_in={1'b0,(a_big?sb:sa),23'd0};
 reg [47:0] product_reg;
 wire [47:0] product=ma*mb;
 wire [47:0] sum_value=subtract?mag-aligned_operand:mag+aligned_operand;
 wire round_up=mag[22]&&((|mag[21:0])||mag[23]);
 wire [24:0] rounded={1'b0,mag[46:23]}+{24'd0,round_up};
 wire [7:0] exp_field=exponent[7:0];
 assign in_ready=rst_n&&state==IDLE;
 function [47:0] shr_jam;input [47:0] v;begin shr_jam={1'b0,v[47:2],v[1]|v[0]};end endfunction
 task complete;input [31:0] value;begin result<=value;out_valid<=1;state<=RESP;end endtask
 always @(posedge clk)begin
 if(!rst_n)begin state<=IDLE;mag<=0;aligned_operand<=0;ma<=0;mb<=0;exponent<=0;shift_left<=0;sign_out<=0;subtract<=0;out_valid<=0;result<=0;end
 else case(state)
 IDLE:if(in_valid)begin a_q<=a;b_q<=b;multiply_q<=multiply;state<=DECODE;end
 DECODE:begin
 if(a_nan||b_nan)complete(32'h7fc00000);
 else if(multiply_q)begin
 sign_out<=a_q[31]^b_q[31];
 if((a_inf&&b_zero)||(b_inf&&a_zero))complete(32'h7fc00000);
 else if(a_inf||b_inf)complete({a_q[31]^b_q[31],8'hff,23'd0});
 else if(a_zero||b_zero)complete({a_q[31]^b_q[31],31'd0});
 else begin
 ma<=sa;mb<=sb;exponent<=$signed({2'b0,ea})+$signed({2'b0,eb})-10'sd127;state<=MUL;
 end
 end else begin
 if(a_inf&&b_inf&&a_q[31]!=b_q[31])complete(32'h7fc00000);
 else if(a_inf)complete(a_q);
 else if(b_inf)complete(b_q);
 else if(a_zero&&b_zero)complete({a_q[31]&b_q[31],31'd0});
 else if(a_zero)complete(b_q);
 else if(b_zero)complete(a_q);
 else begin
 sign_out<=a_big?a_q[31]:b_q[31];subtract<=a_q[31]!=b_q[31];
 exponent<=$signed({2'b0,(a_big?ea:eb)});mag<=large_in;
 if(diff>=8'd47)begin aligned_operand<={47'd0,|small_in};shift_left<=0;state<=SUM;end
 else begin aligned_operand<=small_in;shift_left<=diff;state<=diff==0?SUM:ALIGN;end
 end end end
 ALIGN:begin aligned_operand<=shr_jam(aligned_operand);shift_left<=shift_left-1'b1;if(shift_left==1)state<=SUM;end
 SUM:if(sum_value==0)complete(32'd0);else begin mag<=sum_value;state<=NORM;end
 MUL:begin product_reg<=product;state<=MUL_CAPTURE;end
 MUL_CAPTURE:begin mag<=product_reg;state<=NORM;end
 NORM:begin
 if(exponent<10'sd1)begin mag<=shr_jam(mag);exponent<=exponent+10'sd1;end
 else if(mag[47])begin mag<=shr_jam(mag);exponent<=exponent+10'sd1;end
 else if(!mag[46]&&mag!=0&&exponent>10'sd1)begin mag<=mag<<1;exponent<=exponent-10'sd1;end
 else state<=ROUND;
 end
 ROUND:begin
 if(exponent>=10'sd255)complete({sign_out,8'hff,23'd0});
 else if(rounded[24])begin
 if(exponent==10'sd254)complete({sign_out,8'hff,23'd0});
 else complete({sign_out,(exp_field+8'd1),23'd0});
 end else if(!rounded[23]&&exponent==10'sd1)complete({sign_out,8'd0,rounded[22:0]});
 else complete({sign_out,exp_field,rounded[22:0]});
 end
 RESP:if(out_ready)begin out_valid<=0;state<=IDLE;end
 default:begin out_valid<=0;state<=IDLE;end
 endcase end
endmodule
