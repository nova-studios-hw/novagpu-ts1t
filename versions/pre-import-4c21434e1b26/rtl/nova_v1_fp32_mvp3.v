`timescale 1ns/1ps
// Stage8 row-major 4x4 MVP, XYZ1 -> homogeneous XYZW for 3 vertices.
// 3 vertices x 4 rows x (4 MUL + 3 ADD) = 84 rounded FP32 ops.
// Exactly ONE shared neon_fp32_v076 unit; non-fused float arithmetic.
// This is arithmetic RTL, not a claim of IEEE-754 conformance.
module nova_v1_fp32_mvp3(
  input wire clk,rst_n,
  input wire in_valid,output wire in_ready,
  input wire [511:0] mvp,input wire [287:0] xyz,
  output wire out_valid,input wire out_ready,
  output reg [383:0] xyzw,
  output reg out_error,output reg [15:0] fp_operations
);
 localparam IDLE=3'd0,MS=3'd1,MW=3'd2,AS=3'd3,AW=3'd4,RESP=3'd5;
 reg [2:0] state;
 reg [511:0] m;
 reg [287:0] coords;
 reg [1:0] vi,ri,ci;
 reg [31:0] mulq,acc;
 wire [31:0] coef=m[((ri*4+ci)*32)+:32];
 wire [31:0] src=(ci==3)?32'h3f800000:coords[((vi*3+ci)*32)+:32];
 wire mul=(state==MS);
 wire fp_in_valid=(state==MS||state==AS);
 wire fp_in_ready,fp_out_valid;
 wire [31:0] fp_y;
 neon_fp32_v076 unit_fp32(.clk(clk),.rst_n(rst_n),
   .in_valid(fp_in_valid),.in_ready(fp_in_ready),.multiply(mul),
   .a(mul?coef:acc),.b(mul?src:mulq),
   .out_valid(fp_out_valid),.out_ready(state==MW||state==AW),.result(fp_y));
 assign in_ready=rst_n&&state==IDLE;
 assign out_valid=rst_n&&state==RESP;
 always @(posedge clk) begin
  if(!rst_n) begin
   state<=IDLE;m<=0;coords<=0;xyzw<=0;vi<=0;ri<=0;ci<=0;
   acc<=0;mulq<=0;out_error<=0;fp_operations<=0;
  end else begin
   if(fp_in_valid&&fp_in_ready)fp_operations<=fp_operations+1'b1;
   case(state)
    IDLE:if(in_valid&&in_ready)begin
      m<=mvp;coords<=xyz;xyzw<=0;vi<=0;ri<=0;ci<=0;
      acc<=0;mulq<=0;out_error<=0;fp_operations<=0;state<=MS;
    end
    MS:if(fp_in_ready)state<=MW;
    MW:if(fp_out_valid)begin
      if(fp_y[30:23]==8'hff)out_error<=1;
      mulq<=fp_y;
      if(ci==0)begin acc<=fp_y;ci<=1;state<=MS;end
      else state<=AS;
    end
    AS:if(fp_in_ready)state<=AW;
    AW:if(fp_out_valid)begin
      if(fp_y[30:23]==8'hff)out_error<=1;
      acc<=fp_y;
      if(ci==3)begin
        xyzw[((vi*4+ri)*32)+:32]<=fp_y;
        ci<=0;acc<=0;
        if(ri==3)begin
          ri<=0;
          if(vi==2)state<=RESP;
          else begin vi<=vi+1'b1;state<=MS;end
        end else begin ri<=ri+1'b1;state<=MS;end
      end else begin ci<=ci+1'b1;state<=MS;end
    end
    RESP:if(out_ready)state<=IDLE;
    default:state<=IDLE;
   endcase
  end
 end
endmodule
