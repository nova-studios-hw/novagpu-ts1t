`timescale 1ns/1ps
// Exact Moller-Trumbore on a signed 12-bit quantized grid.
// Packed vectors: {z,y,x}. One shared signed 28x14 multiplier.
// PIPE_MUL stages operand selection, multiplication, then accumulation.
// State/step stay fixed until the captured product has been consumed.
module ttu_triangle #(parameter PIPE_MUL=0)(
 input wire clk,rst_n,req_valid,output wire req_ready,
 input wire [35:0] origin,direction,v0,v1,v2,
 output reg rsp_valid,input wire rsp_ready,output reg hit,
 output reg [43:0] t_num,u_num,v_num,den
);
 localparam IDLE=0,P=1,D=2,U=3,Q=4,V=5,T=6,TEST=7,RESP=8,NORMALIZE=9;
 reg [3:0] state;reg [2:0] step;
 reg signed [13:0] e1[0:2],e2[0:2],s[0:2],dir[0:2];
 reg signed [27:0] p[0:2],q[0:2];
 reg signed [27:0] mul_a;
 reg signed [13:0] mul_b;
 reg signed [27:0] mul_a_reg;
 reg signed [13:0] mul_b_reg;
 wire signed [27:0] product_a=PIPE_MUL!=0 ? mul_a_reg:mul_a;
 wire signed [13:0] product_b=PIPE_MUL!=0 ? mul_b_reg:mul_b;
 wire signed [41:0] product_raw=product_a*product_b;
 reg signed [41:0] product_reg;
 reg [1:0] mul_phase;
 wire mul_state=state==P||state==Q||state==D||state==U||state==V||state==T;
 wire signed [41:0] product=PIPE_MUL!=0 ? product_reg:product_raw;
 wire signed [43:0] ext_product={{2{product[41]}},product};
 reg signed [43:0] acc,first,det,un,vn,tn;
 wire signed [43:0] total=acc+ext_product;
 reg [43:0] ad,au,av,at;
 reg signed [43:0] su,sv,st;

 wire [44:0] uvsum={1'b0,au}+{1'b0,av};
 integer i,j,k,c;
 function signed [13:0] coord;
 input [35:0] vec;input integer axis;
 reg signed [11:0] part;
 begin part=vec[axis*12+:12];coord={{2{part[11]}},part};end
 endfunction
 assign req_ready=rst_n&&state==IDLE;
 always @* begin
 mul_a=0;mul_b=0;c=step>>1;j=0;k=0;
 case(c)
 0:begin j=1;k=2;end
 1:begin j=2;k=0;end
 default:begin j=0;k=1;end
 endcase
 case(state)
 P:if(!step[0])begin mul_a=dir[j];mul_b=e2[k];end else begin mul_a=dir[k];mul_b=e2[j];end
 Q:if(!step[0])begin mul_a=s[j];mul_b=e1[k];end else begin mul_a=s[k];mul_b=e1[j];end
 D:begin mul_a=p[step];mul_b=e1[step];end
 U:begin mul_a=p[step];mul_b=s[step];end
 V:begin mul_a=q[step];mul_b=dir[step];end
 T:begin mul_a=q[step];mul_b=e2[step];end
 default:begin end
 endcase
 end
 always @(posedge clk) begin
 if(!rst_n)begin mul_a_reg<=0;mul_b_reg<=0;product_reg<=0;mul_phase<=0;state<=IDLE;step<=0;acc<=0;first<=0;det<=0;un<=0;vn<=0;tn<=0;rsp_valid<=0;hit<=0;t_num<=0;u_num<=0;v_num<=0;den<=0;end
 // The reported R6 path began at step, crossed the operand selectors and
 // multiplier, and ended at product_reg. Capture both signed operands before
 // multiplication so those operations no longer share a combinational path.
 else if(PIPE_MUL!=0&&mul_state&&mul_phase==0)begin
 mul_a_reg<=mul_a;mul_b_reg<=mul_b;mul_phase<=1;
 end
 else if(PIPE_MUL!=0&&mul_state&&mul_phase==1)begin
 product_reg<=product_raw;mul_phase<=2;
 end
 else begin
 mul_phase<=0;
 case(state)
 IDLE:if(req_valid)begin
 for(i=0;i<3;i=i+1)begin
 e1[i]<=coord(v1,i)-coord(v0,i);e2[i]<=coord(v2,i)-coord(v0,i);
 s[i]<=coord(origin,i)-coord(v0,i);dir[i]<=coord(direction,i);
 end
 step<=0;acc<=0;state<=P;
 end
 P,Q:begin
 if(!step[0])first<=ext_product;
 else if(state==P)p[step>>1]<=first-ext_product;
 else q[step>>1]<=first-ext_product;
 if(step==5)begin step<=0;acc<=0;state<=state==P?D:V;end
 else step<=step+1;
 end
 D,U,V,T:begin
 if(step==2)begin
 step<=0;acc<=0;
 case(state)
 D:begin det<=total;state<=U;end
 U:begin un<=total;state<=Q;end
 V:begin vn<=total;state<=T;end
 T:begin tn<=total;state<=NORMALIZE;end
 endcase
 end else begin acc<=total;step<=step+1;end
 end
 NORMALIZE:begin
 ad<=det<0?-det:det;au<=det<0?-un:un;av<=det<0?-vn:vn;at<=det<0?-tn:tn;
 su<=det<0?-un:un;sv<=det<0?-vn:vn;st<=det<0?-tn:tn;state<=TEST;
 end
 TEST:begin
 hit<=det!=0&&su>=0&&sv>=0&&st>=0&&uvsum<={1'b0,ad};
 t_num<=at;u_num<=au;v_num<=av;den<=ad;rsp_valid<=1;state<=RESP;
 end
 RESP:if(rsp_ready)begin rsp_valid<=0;state<=IDLE;end
 default:state<=IDLE;
 endcase
 end
 end
endmodule
