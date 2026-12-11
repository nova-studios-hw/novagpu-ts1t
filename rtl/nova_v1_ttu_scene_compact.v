`timescale 1ns/1ps
// Stage 11: exact unsigned 64x64 -> 128 multiplier, two 64-bit accumulator
// slices to avoid a 128-bit carry propagation path in a single clock.
// Ready/valid and numerical results are unchanged; latency is 128 cycles.
module nova_v1_mul64_serial(
 input wire clk,rst_n,input wire start,output wire ready,
 input wire [63:0] a,b,
 output reg out_valid,input wire out_ready,output reg [127:0] product
);
 reg busy,hi_half;
 reg [5:0] count;
 reg [63:0] shifted_lo,shifted_hi,shifted_b;
 reg [63:0] accum_lo,accum_hi;
 reg carry_lo;
 wire [64:0] lo_sum={1'b0,accum_lo}+
                  {1'b0,(shifted_b[0]?shifted_lo:64'd0)};
 wire [64:0] hi_sum={1'b0,accum_hi}+
                  {1'b0,(shifted_b[0]?shifted_hi:64'd0)}+
                  {{64{1'b0}},carry_lo};
 assign ready=rst_n&&!busy&&!out_valid;
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin
   busy<=0;hi_half<=0;count<=0;
   shifted_lo<=0;shifted_hi<=0;shifted_b<=0;
   accum_lo<=0;accum_hi<=0;carry_lo<=0;
   out_valid<=0;product<=0;
  end else begin
   if(out_valid&&out_ready)out_valid<=0;
   if(start&&ready)begin
    busy<=1;hi_half<=0;count<=0;
    shifted_lo<=a;shifted_hi<=0;shifted_b<=b;
    accum_lo<=0;accum_hi<=0;carry_lo<=0;
   end else if(busy)begin
    if(!hi_half)begin
     accum_lo<=lo_sum[63:0];
     carry_lo<=lo_sum[64];
     hi_half<=1;
    end else begin
     accum_hi<=hi_sum[63:0];
     hi_half<=0;
     shifted_hi<={shifted_hi[62:0],shifted_lo[63]};
     shifted_lo<=shifted_lo<<1;
     shifted_b<=shifted_b>>1;
     if(count==6'd63)begin
      product<={hi_sum[63:0],accum_lo};
      out_valid<=1;busy<=0;
     end else count<=count+1'b1;
    end
   end
  end
 end
endmodule

// Stage 11 timing-oriented implementation of the SAME exact Moller-Trumbore
// integer intersection as stage 10. Latched triangle fetch, edge derivation,
// six cross products and four triple-dot products occur in separate cycles.
// One 18x18 multiplier serves cross products; one 18x14 multiplier computes
// signed 18x39 dot terms in three base-2^13 pieces. No 64x39 multiply chain.
// Arithmetic stays exact in 64-bit signed sums (18*39*3 fits 64 bits).
// No change to protocol, ray semantics, nearest-hit rational ordering, NTRI,
// or to any other NovaGPU module. More cycles per ray are intentional.
module nova_v1_ttu_scene_compact #(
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
 localparam [4:0] IDLE=0,SCAN=1,FETCH=2,EDGE_CALC=3,
  CROSS_CALC=4,DOT_MUL=5,DOT_ACC=6,NORM=7,HIT_TEST=8,
  BOUND_LOW=9,BOUND_HIGH=10,BOUND_TEST=11,
  MUL_A=12,WAIT_A=13,MUL_B=14,WAIT_B=15,
  NEXT=16,FINISH=17,RESP=18,HIT_SUM=19,COMPARE=20,
  CROSS_SELECT=21,DOT_SELECT=22;
 reg cmp_hi_lt,cmp_hi_eq,cmp_lo_lt;
 reg [4:0] state;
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
 reg signed [15:0] vx0,vy0,vz0,vx1,vy1,vz1,vx2,vy2,vz2;
 reg signed [17:0] ex1,ey1,ez1,ex2,ey2,ez2,tx,ty,tz;
 reg signed [38:0] px,py,pz,qx,qy,qz;
 reg [4:0] cross_step;
 reg signed [35:0] first_product,second_product;
 reg signed [17:0] cross_a_q,cross_b_q;
 reg [3:0] dot_step;
 reg [1:0] limb;
 reg signed [31:0] part_product;
 reg signed [17:0] dot_a_q;
 reg signed [13:0] dot_chunk_q;
 reg signed [63:0] dot_acc,det_raw,u_raw,v_raw,t_raw;
 reg signed [63:0] det_abs,u_abs,v_abs,t_abs;
 reg signed [64:0] uv_sum_reg;
 reg nonneg_hit;
 // Shift-add 64x16 max_t scale, split into 40-bit slices per 1-bit step.
 // No 80-bit combinational multiply or 80-bit single-cycle adder.
 reg [79:0] bound_acc,bound_shift;
 reg [15:0] bound_bits;
 reg [3:0] bound_step;
 reg bound_carry;
 wire [40:0] bound_lo_sum={1'b0,bound_acc[39:0]}+
   {1'b0,(bound_bits[0]?bound_shift[39:0]:40'd0)};
 wire [40:0] bound_hi_sum={1'b0,bound_acc[79:40]}+
   {1'b0,(bound_bits[0]?bound_shift[79:40]:40'd0)}+
   {{40{1'b0}},bound_carry};

 assign clear_ready=rst_n&&state==IDLE;
 assign load_ready=rst_n&&state==IDLE&&!clear_valid;
 assign ray_ready=rst_n&&state==IDLE&&!clear_valid&&!load_valid;
 assign result_valid=rst_n&&state==RESP;

 // Only a selected 18x18 product is active per CROSS_CALC cycle.
 reg signed [17:0] cross_a,cross_b;
 always @* begin
  cross_a=0;cross_b=0;
  case(cross_step)
   0:begin cross_a=dy;cross_b=ez2;end
   1:begin cross_a=dz;cross_b=ey2;end
   3:begin cross_a=dz;cross_b=ex2;end
   4:begin cross_a=dx;cross_b=ez2;end
   6:begin cross_a=dx;cross_b=ey2;end
   7:begin cross_a=dy;cross_b=ex2;end
   9:begin cross_a=ty;cross_b=ez1;end
   10:begin cross_a=tz;cross_b=ey1;end
   12:begin cross_a=tz;cross_b=ex1;end
   13:begin cross_a=tx;cross_b=ez1;end
   15:begin cross_a=tx;cross_b=ey1;end
   16:begin cross_a=ty;cross_b=ex1;end
   default:begin end
  endcase
 end
 wire signed [35:0] cross_product=$signed(cross_a_q)*$signed(cross_b_q);
 wire signed [38:0] cross_diff=$signed(first_product)-$signed(second_product);

 // 12 signed 18x39 dot terms: det, u, v and t, each a sum of 3 terms.
 reg signed [17:0] dot_a;
 reg signed [38:0] dot_b;
 always @* begin
  dot_a=0;dot_b=0;
  case(dot_step)
   0:begin dot_a=ex1;dot_b=px;end
   1:begin dot_a=ey1;dot_b=py;end
   2:begin dot_a=ez1;dot_b=pz;end
   3:begin dot_a=tx;dot_b=px;end
   4:begin dot_a=ty;dot_b=py;end
   5:begin dot_a=tz;dot_b=pz;end
   6:begin dot_a=dx;dot_b=qx;end
   7:begin dot_a=dy;dot_b=qy;end
   8:begin dot_a=dz;dot_b=qz;end
   9:begin dot_a=ex2;dot_b=qx;end
   10:begin dot_a=ey2;dot_b=qy;end
   11:begin dot_a=ez2;dot_b=qz;end
   default:begin end
  endcase
 end
 reg signed [13:0] dot_chunk;
 always @* begin
  dot_chunk=0;
  case(limb)
   0:dot_chunk=$signed({1'b0,dot_b[12:0]});
   1:dot_chunk=$signed({1'b0,dot_b[25:13]});
   2:dot_chunk=$signed(dot_b[38:26]);
   default:begin end
  endcase
 end
 wire signed [31:0] dot_part=$signed(dot_a_q)*$signed(dot_chunk_q);
 wire signed [63:0] part_ext=$signed(part_product);
 wire signed [63:0] aligned_part=(limb==0)?part_ext:
   ((limb==1)?(part_ext<<<13):(part_ext<<<26));
 wire signed [63:0] acc_next=dot_acc+aligned_part;
 wire signed [64:0] uv_sum=$signed({1'b0,u_abs})+$signed({1'b0,v_abs});

 wire mult_ready,mult_done;
 wire [127:0] mult_product;
 wire [63:0] mul_a=(state==MUL_A)?cand_num:best_num;
 wire [63:0] mul_b=(state==MUL_A)?best_den:cand_den;
 nova_v1_mul64_serial mult_nearest(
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
   vx0<=0;vy0<=0;vz0<=0;vx1<=0;vy1<=0;vz1<=0;
   vx2<=0;vy2<=0;vz2<=0;
   ex1<=0;ey1<=0;ez1<=0;ex2<=0;ey2<=0;ez2<=0;
   tx<=0;ty<=0;tz<=0;px<=0;py<=0;pz<=0;qx<=0;qy<=0;qz<=0;
   cross_step<=0;first_product<=0;second_product<=0;
   cross_a_q<=0;cross_b_q<=0;dot_a_q<=0;dot_chunk_q<=0;
   dot_step<=0;limb<=0;part_product<=0;dot_acc<=0;
   det_raw<=0;u_raw<=0;v_raw<=0;t_raw<=0;
   det_abs<=0;u_abs<=0;v_abs<=0;t_abs<=0;
   uv_sum_reg<=0;nonneg_hit<=0;
   bound_acc<=0;bound_shift<=0;bound_bits<=0;
   bound_step<=0;bound_carry<=0;
  end else case(state)
   IDLE:if(clear_valid&&clear_ready)begin
    live<=0;scene_count<=0;
   end else if(load_valid&&load_ready)begin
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
   SCAN:if(live[idx])begin
    triangles_tested<=triangles_tested+1'b1;state<=FETCH;
   end else state<=NEXT;
   FETCH:begin
    vx0<=x0[idx];vy0<=y0[idx];vz0<=z0[idx];
    vx1<=x1[idx];vy1<=y1[idx];vz1<=z1[idx];
    vx2<=x2[idx];vy2<=y2[idx];vz2<=z2[idx];
    state<=EDGE_CALC;
   end
   EDGE_CALC:begin
    ex1<=$signed(vx1)-$signed(vx0);
    ey1<=$signed(vy1)-$signed(vy0);
    ez1<=$signed(vz1)-$signed(vz0);
    ex2<=$signed(vx2)-$signed(vx0);
    ey2<=$signed(vy2)-$signed(vy0);
    ez2<=$signed(vz2)-$signed(vz0);
    tx<=$signed(ox)-$signed(vx0);
    ty<=$signed(oy)-$signed(vy0);
    tz<=$signed(oz)-$signed(vz0);
    cross_step<=0;state<=CROSS_SELECT;
   end
   CROSS_SELECT:begin
    cross_a_q<=cross_a;
    cross_b_q<=cross_b;
    state<=CROSS_CALC;
   end
   CROSS_CALC:begin
    case(cross_step)
     0,3,6,9,12,15:first_product<=cross_product;
     1,4,7,10,13,16:second_product<=cross_product;
     2:px<=cross_diff;
     5:py<=cross_diff;
     8:pz<=cross_diff;
     11:qx<=cross_diff;
     14:qy<=cross_diff;
     17:qz<=cross_diff;
     default:begin end
    endcase
    if(cross_step==17)begin
     dot_step<=0;limb<=0;dot_acc<=0;
     state<=DOT_SELECT;
    end else begin cross_step<=cross_step+1'b1;state<=CROSS_SELECT;end
   end
   DOT_SELECT:begin
    dot_a_q<=dot_a;
    dot_chunk_q<=dot_chunk;
    state<=DOT_MUL;
   end
   DOT_MUL:begin
    part_product<=dot_part;
    state<=DOT_ACC;
   end
   DOT_ACC:begin
    if(limb!=2)begin
     dot_acc<=acc_next;
     limb<=limb+1'b1;
    end else begin
     limb<=0;
     if(dot_step==2)begin det_raw<=acc_next;dot_acc<=0;end
     else if(dot_step==5)begin u_raw<=acc_next;dot_acc<=0;end
     else if(dot_step==8)begin v_raw<=acc_next;dot_acc<=0;end
     else if(dot_step==11)begin t_raw<=acc_next;dot_acc<=0;end
     else dot_acc<=acc_next;
     dot_step<=dot_step+1'b1;
    end
    if(limb==2 && dot_step==11)state<=NORM;
    else state<=DOT_SELECT;
   end
   NORM:begin
    det_abs<=det_raw<0?-det_raw:det_raw;
    u_abs<=det_raw<0?-u_raw:u_raw;
    v_abs<=det_raw<0?-v_raw:v_raw;
    t_abs<=det_raw<0?-t_raw:t_raw;
    state<=HIT_SUM;
   end
   HIT_SUM:begin
    uv_sum_reg<=uv_sum;
    nonneg_hit<=det_abs!=0 && u_abs>=0 && v_abs>=0 && t_abs>0;
    state<=HIT_TEST;
   end
   HIT_TEST:begin
    if(!(nonneg_hit && uv_sum_reg<=$signed({1'b0,det_abs})))state<=NEXT;
    else begin
     bound_acc<=0;
     bound_shift<={16'd0,det_abs};
     bound_bits<=bound_t;
     bound_step<=0;bound_carry<=0;
     state<=BOUND_LOW;
    end
   end
   BOUND_LOW:begin
    bound_acc[39:0]<=bound_lo_sum[39:0];
    bound_carry<=bound_lo_sum[40];
    state<=BOUND_HIGH;
   end
   BOUND_HIGH:begin
    bound_acc[79:40]<=bound_hi_sum[39:0];
    bound_shift<=bound_shift<<1;
    bound_bits<=bound_bits>>1;
    if(bound_step==4'd15)state<=BOUND_TEST;
    else begin bound_step<=bound_step+1'b1;state<=BOUND_LOW;end
   end
   BOUND_TEST:begin
    if($unsigned(t_abs)<=$unsigned(bound_acc))begin
     if(!best_hit)begin
      best_hit<=1;best_index<=idx;
      best_num<=t_abs;best_den<=det_abs;
      state<=NEXT;
     end else begin
      cand_num<=t_abs;cand_den<=det_abs;state<=MUL_A;
     end
    end else state<=NEXT;
   end
   MUL_A:if(mult_ready)state<=WAIT_A;
   WAIT_A:if(mult_done)begin left_product<=mult_product;state<=MUL_B;end
   MUL_B:if(mult_ready)state<=WAIT_B;
   WAIT_B:if(mult_done)begin
    cmp_hi_lt<=left_product[127:64]<mult_product[127:64];
    cmp_hi_eq<=left_product[127:64]==mult_product[127:64];
    cmp_lo_lt<=left_product[63:0]<mult_product[63:0];state<=COMPARE;
   end
   COMPARE:begin
    if(cmp_hi_lt||(cmp_hi_eq&&cmp_lo_lt))begin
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
