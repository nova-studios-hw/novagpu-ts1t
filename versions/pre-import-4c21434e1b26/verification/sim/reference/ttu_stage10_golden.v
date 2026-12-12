`timescale 1ns/1ps
// Exact 64x64 unsigned multiplication, one 1-bit partial product per cycle.
// Used for nearest-intersection rational comparisons, not in raster FPS path.
module nova_v1_mul64_serial_reference(
 input wire clk,rst_n,input wire start,output wire ready,
 input wire [63:0] a,b,
 output reg out_valid,input wire out_ready,output reg [127:0] product
);
 reg busy;
 reg [5:0] count;
 reg [127:0] shifted_a,acc;
 reg [63:0] shifted_b;
 assign ready=rst_n&&!busy&&!out_valid;
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin
   busy<=0;count<=0;shifted_a<=0;shifted_b<=0;
   acc<=0;out_valid<=0;product<=0;
  end else begin
   if(out_valid&&out_ready)out_valid<=0;
   if(start&&ready)begin
    busy<=1;count<=0;shifted_a<={64'd0,a};shifted_b<=b;acc<=0;
   end else if(busy)begin
    acc<=acc+(shifted_b[0]?shifted_a:128'd0);
    shifted_a<=shifted_a<<1;
    shifted_b<=shifted_b>>1;
    if(count==6'd63)begin
     product<=acc+(shifted_b[0]?shifted_a:128'd0);
     out_valid<=1;busy<=0;
    end else count<=count+1'b1;
   end
  end
 end
endmodule

// Same exact signed-int16 ray/triangle geometric formulation as the historical
// TTU, but nearest-hit order uses ONE serial 64x64 multiplier (twice) instead
// of two combinational 128-bit products. No BVH. 8 triangles, one ray at a time.
// Long latency is an explicit capacity-vs-throughput tradeoff.
module nova_v1_ttu_scene_compact_reference #(
 parameter NTRI=8,parameter IDX_W=$clog2(NTRI)
)(
 input wire clk,rst_n,
 input wire clear_valid,output wire clear_ready,
 input wire load_valid,output wire load_ready,
 input wire [IDX_W-1:0] load_index,input wire [143:0] load_vertices,
 input wire ray_valid,output wire ray_ready,
 input wire signed [15:0] origin_x,origin_y,origin_z,
 input wire signed [15:0] dir_x,dir_y,dir_z,
 input wire [15:0] max_t,
 output wire result_valid,input wire result_ready,
 output reg result_hit,output reg [IDX_W-1:0] result_index,
 output reg [63:0] result_t_num,result_t_den,
 output reg result_error,
 output reg [15:0] scene_count,output reg [31:0] triangles_tested
);
 localparam IDLE=4'd0,SCAN=4'd1,MUL_A=4'd2,WAIT_A=4'd3,
            MUL_B=4'd4,WAIT_B=4'd5,NEXT=4'd6,FINISH=4'd7,RESP=4'd8;
 reg [3:0] state;
 reg [NTRI-1:0] live;
 reg signed [15:0] x0[0:NTRI-1],y0[0:NTRI-1],z0[0:NTRI-1];
 reg signed [15:0] x1[0:NTRI-1],y1[0:NTRI-1],z1[0:NTRI-1];
 reg signed [15:0] x2[0:NTRI-1],y2[0:NTRI-1],z2[0:NTRI-1];
 reg signed [15:0] ox,oy,oz,dx,dy,dz;
 reg [15:0] bound_t;
 reg [IDX_W-1:0] idx,best_index;
 reg best_hit;
 reg [63:0] best_num,best_den,cand_num,cand_den;
 reg [127:0] left_product;
 assign clear_ready=rst_n&&state==IDLE;
 assign load_ready=rst_n&&state==IDLE&&!clear_valid;
 assign ray_ready=rst_n&&state==IDLE&&!clear_valid&&!load_valid;
 assign result_valid=rst_n&&state==RESP;
 wire signed [17:0] ex1=$signed(x1[idx])-$signed(x0[idx]);
 wire signed [17:0] ey1=$signed(y1[idx])-$signed(y0[idx]);
 wire signed [17:0] ez1=$signed(z1[idx])-$signed(z0[idx]);
 wire signed [17:0] ex2=$signed(x2[idx])-$signed(x0[idx]);
 wire signed [17:0] ey2=$signed(y2[idx])-$signed(y0[idx]);
 wire signed [17:0] ez2=$signed(z2[idx])-$signed(z0[idx]);
 wire signed [17:0] tx=$signed(ox)-$signed(x0[idx]);
 wire signed [17:0] ty=$signed(oy)-$signed(y0[idx]);
 wire signed [17:0] tz=$signed(oz)-$signed(z0[idx]);
 wire signed [38:0] px=$signed(dy)*$signed(ez2)-$signed(dz)*$signed(ey2);
 wire signed [38:0] py=$signed(dz)*$signed(ex2)-$signed(dx)*$signed(ez2);
 wire signed [38:0] pz=$signed(dx)*$signed(ey2)-$signed(dy)*$signed(ex2);
 wire signed [38:0] qx=$signed(ty)*$signed(ez1)-$signed(tz)*$signed(ey1);
 wire signed [38:0] qy=$signed(tz)*$signed(ex1)-$signed(tx)*$signed(ez1);
 wire signed [38:0] qz=$signed(tx)*$signed(ey1)-$signed(ty)*$signed(ex1);
 wire signed [63:0] det=$signed(ex1)*$signed(px)+
                       $signed(ey1)*$signed(py)+$signed(ez1)*$signed(pz);
 wire signed [63:0] uraw=$signed(tx)*$signed(px)+
                        $signed(ty)*$signed(py)+$signed(tz)*$signed(pz);
 wire signed [63:0] vraw=$signed(dx)*$signed(qx)+
                        $signed(dy)*$signed(qy)+$signed(dz)*$signed(qz);
 wire signed [63:0] traw=$signed(ex2)*$signed(qx)+
                        $signed(ey2)*$signed(qy)+$signed(ez2)*$signed(qz);
 wire neg=(det<0);
 wire signed [63:0] det_abs=neg?-det:det;
 wire signed [63:0] u=neg?-uraw:uraw;
 wire signed [63:0] v=neg?-vraw:vraw;
 wire signed [63:0] t=neg?-traw:traw;
 wire [79:0] max_scaled=$unsigned(det_abs)*$unsigned(bound_t);
 wire hit_candidate=live[idx]&&det_abs!=0&&u>=0&&v>=0&&
      $signed({1'b0,u})+$signed({1'b0,v})<=$signed({1'b0,det_abs})&&
      t>0&&$unsigned(t)<=$unsigned(max_scaled);
 wire mult_ready,mult_done;
 wire [127:0] mult_product;
 wire [63:0] mul_a=(state==MUL_A)?cand_num:best_num;
 wire [63:0] mul_b=(state==MUL_A)?best_den:cand_den;
 nova_v1_mul64_serial_reference mult_nearest(
  .clk(clk),.rst_n(rst_n),.start(state==MUL_A||state==MUL_B),
  .ready(mult_ready),.a(mul_a),.b(mul_b),
  .out_valid(mult_done),.out_ready(state==WAIT_A||state==WAIT_B),
  .product(mult_product)
 );
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin
   state<=IDLE;live<=0;scene_count<=0;triangles_tested<=0;
   ox<=0;oy<=0;oz<=0;dx<=0;dy<=0;dz<=0;bound_t<=0;idx<=0;
   best_hit<=0;best_index<=0;best_num<=0;best_den<=0;
   cand_num<=0;cand_den<=0;left_product<=0;
   result_hit<=0;result_index<=0;result_t_num<=0;
   result_t_den<=0;result_error<=0;
  end else case(state)
   IDLE:if(clear_valid&&clear_ready)begin live<=0;scene_count<=0;end
    else if(load_valid&&load_ready)begin
     if(!live[load_index])scene_count<=scene_count+1'b1;
     live[load_index]<=1;
     x0[load_index]<=load_vertices[15:0];
     y0[load_index]<=load_vertices[31:16];
     z0[load_index]<=load_vertices[47:32];
     x1[load_index]<=load_vertices[63:48];
     y1[load_index]<=load_vertices[79:64];
     z1[load_index]<=load_vertices[95:80];
     x2[load_index]<=load_vertices[111:96];
     y2[load_index]<=load_vertices[127:112];
     z2[load_index]<=load_vertices[143:128];
    end else if(ray_valid&&ray_ready)begin
     ox<=origin_x;oy<=origin_y;oz<=origin_z;
     dx<=dir_x;dy<=dir_y;dz<=dir_z;bound_t<=max_t;
     idx<=0;best_hit<=0;best_index<=0;best_num<=0;best_den<=0;
     triangles_tested<=0;
     result_hit<=0;result_index<=0;result_t_num<=0;
     result_t_den<=0;result_error<=0;
     if(dir_x==0&&dir_y==0&&dir_z==0)begin
      result_error<=1;state<=RESP;
     end else state<=SCAN;
    end
   SCAN:begin
    if(live[idx])triangles_tested<=triangles_tested+1'b1;
    if(hit_candidate)begin
     if(!best_hit)begin
      best_hit<=1;best_index<=idx;
      best_num<=t;best_den<=det_abs;
      state<=NEXT;
     end else begin
      cand_num<=t;cand_den<=det_abs;state<=MUL_A;
     end
    end else state<=NEXT;
   end
   MUL_A:if(mult_ready)state<=WAIT_A;
   WAIT_A:if(mult_done)begin left_product<=mult_product;state<=MUL_B;end
   MUL_B:if(mult_ready)state<=WAIT_B;
   WAIT_B:if(mult_done)begin
    if(left_product<mult_product)begin
     best_index<=idx;best_num<=cand_num;best_den<=cand_den;
    end
    state<=NEXT;
   end
   NEXT:if(idx==NTRI-1)state<=FINISH;
    else begin idx<=idx+1'b1;state<=SCAN;end
   FINISH:begin
    result_hit<=best_hit;result_index<=best_index;
    result_t_num<=best_num;result_t_den<=best_den;state<=RESP;
   end
   RESP:if(result_ready)state<=IDLE;
   default:state<=IDLE;
  endcase
 end
endmodule
