`timescale 1ns/1ps
// Stage9 replacement for Stage8 viewport projector.
// MVP clip coordinates + UV in signed Q16.16. Six signed quotients per
// vertex are now serialized through one restoring divider, not six wide
// combinational '/' operators. Nominal latency: 18*64 + control clocks.
// Triangle output ABI is unchanged. Throughput is area-first, not 60 FPS.
module nova_v1_stage8_project(
 input wire clk,rst_n,
 input wire tri_valid,output wire tri_ready,
 input wire [575:0] tri_vertices,input wire [15:0] color_rgb565,
 input wire profile_standard,
 output wire out_valid,input wire out_ready,
 output reg [423:0] out_triangle,
 output reg out_degenerate,
 output reg out_error
);
 localparam IDLE=0,SEND=1,WAIT=2,BOUND=3,OFFSET=4,SCALE=5,WRITEBACK=6,FINISH=7,RESP=8,FINISH_TEST=9;
 reg [3:0] state;
 reg signed [63:0] quotient_q;
 reg signed [17:0] bounded_q;
 reg [17:0] offset_q;
 reg [15:0] scale_q;
 reg [33:0] product_q;
 reg [575:0] vertex_q;
 reg [423:0] prepared;
 reg signed [31:0] colleft_q,colright_q;
 reg bad;
 reg profile_q;
 reg [1:0] vertex_id;
 reg [2:0] component;
 wire [191:0] vert=vertex_q[vertex_id*192+:192];
 wire signed [31:0] vx=vert[31:0],vy=vert[63:32],vz=vert[95:64];
 wire signed [31:0] vw=vert[127:96],vu=vert[159:128],vv=vert[191:160];
 reg signed [31:0] value;
 always @*begin
   case(component)
     0:value=vx;1:value=vy;2:value=vz;
     3:value=vu;4:value=vv;
     default:value=32'sd0;
   endcase
 end
 wire signed [63:0] extended={{32{value[31]}},value};
 wire signed [63:0] num=(component==5)?64'sd4294967296:(extended<<<16);
 wire signed [63:0] den=(vw==0)?64'sd1:{{32{vw[31]}},vw};
 wire div_ready,div_valid,div_zero;
 wire signed [63:0] short_result;
 nova_v1_stage9_divider #(.W(64)) divider(
   .clk(clk),.rst_n(rst_n),
   .in_valid(state==SEND),.in_ready(div_ready),
   .numerator(num),.denominator(den),
   .out_valid(div_valid),.out_ready(state==WAIT),
   .quotient(short_result),.divide_by_zero(div_zero));
 wire signed [31:0] ax=$signed({4'b0000,prepared[11:0]});
 wire signed [31:0] ay=$signed({4'b0000,prepared[23:12]});
 wire signed [31:0] bx=$signed({4'b0000,prepared[35:24]});
 wire signed [31:0] by=$signed({4'b0000,prepared[47:36]});
 wire signed [31:0] cx=$signed({4'b0000,prepared[59:48]});
 wire signed [31:0] cy=$signed({4'b0000,prepared[71:60]});
 // Products are bounded by 12-bit viewport coordinates: 32 bits suffice.
 // Register both products before equality and out_error assignment.
 assign tri_ready=rst_n&&state==IDLE;
 assign out_valid=rst_n&&state==RESP;
 always @(posedge clk)begin
  if(!rst_n)begin
    state<=IDLE;vertex_q<=0;prepared<=0;out_triangle<=0;
    out_error<=0;bad<=0;profile_q<=0;vertex_id<=0;component<=0;
    colleft_q<=0;colright_q<=0;
  end else case(state)
   IDLE:if(tri_valid&&tri_ready)begin
     vertex_q<=tri_vertices;prepared<={color_rgb565,408'd0};
     profile_q<=profile_standard;vertex_id<=0;component<=0;
     bad<=0;out_error<=0;state<=SEND;
   end
   SEND:if(div_ready)begin
     if(vw<32'sd256)bad<=1;
     state<=WAIT;
   end
   WAIT:if(div_valid)begin
     if(div_zero)bad<=1;
     quotient_q<=short_result;
     if(component<3)state<=BOUND;
     else state<=WRITEBACK;
   end
   // Clamping NDC before its monotone viewport transform bounds the multiplier.
   BOUND:begin
     if(quotient_q < -64'sd65536)bounded_q<=-18'sd65536;
     else if(quotient_q > 64'sd65536)bounded_q<=18'sd65536;
     else bounded_q<=quotient_q[17:0];
     state<=OFFSET;
   end
   OFFSET:begin
     // Unsigned offset is in [0,131072], including both viewport edges.
     if(component==1)offset_q<=18'd65536-$unsigned(bounded_q);
     else offset_q<=18'd65536+$unsigned(bounded_q);
     case(component)
       0:scale_q<=profile_q ? 16'd640 : 16'd320;
       1:scale_q<=profile_q ? 16'd480 : 16'd180;
       default:scale_q<=16'd65535;
     endcase
     state<=SCALE;
   end
   SCALE:begin
     product_q<=offset_q*scale_q;
     state<=WRITEBACK;
   end
   WRITEBACK:begin
     case(component)
       0:prepared[(vertex_id*2)*12+:12]<=product_q[28:17];
       1:prepared[(vertex_id*2+1)*12+:12]<=product_q[28:17];
       2:prepared[72+vertex_id*16+:16]<=(&product_q[32:17]) ? 16'd65534 : product_q[32:17];
       3:prepared[120+vertex_id*96+:32]<=quotient_q[31:0];
       4:prepared[152+vertex_id*96+:32]<=quotient_q[31:0];
       5:prepared[184+vertex_id*96+:32]<=quotient_q[31:0];
     endcase
     if(component>=3 && (quotient_q>64'sd2147483647 ||
        quotient_q < -64'sd2147483648 || (component==5 && quotient_q<0)))bad<=1;
     if(component==5)begin
       if(vertex_id==2)state<=FINISH;
       else begin vertex_id<=vertex_id+1'b1;component<=0;state<=SEND;end
     end else begin component<=component+1'b1;state<=SEND;end
   end
   FINISH:begin
     colleft_q<=(bx-ax)*(cy-ay);
     colright_q<=(by-ay)*(cx-ax);
     state<=FINISH_TEST;
   end
   FINISH_TEST:begin
     out_triangle<=prepared;
     out_error<=bad;
     out_degenerate<=colleft_q==colright_q;
     state<=RESP;
   end
   RESP:if(out_ready)state<=IDLE;
   default:state<=IDLE;
  endcase
 end
endmodule

