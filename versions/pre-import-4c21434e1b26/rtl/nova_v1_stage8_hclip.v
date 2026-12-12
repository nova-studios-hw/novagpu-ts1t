`timescale 1ns/1ps
// NovaGPU 1.0 Stage13R - register-separated homogeneous clipper.
// The previous stage13 path was count/edge_idx/use_a -> 12x192-bit vertex
// mux -> distance/carry chain -> DSP multiply -> vertex array write.
// This design registers each boundary and decomposes Q16.16 interpolation
// into 16x17 and 17x18 products. No clock or SDC relaxation is required.
// Output triangle order and handshake are intended to match stage13.
module nova_v1_stage8_hclip #(parameter MAX_VERTS=12)(
 input wire clk,rst_n,input wire in_valid,output wire in_ready,
 input wire [575:0] in_vertices,
 output wire tri_valid,input wire tri_ready,
 output wire [575:0] tri_vertices,output wire tri_last,
 output wire done_valid,input wire done_ready,
 output reg clip_error,output reg [3:0] polygon_count
);
 localparam [3:0]
   IDLE=4'd0, FETCH=4'd1, DIST=4'd2, DECIDE=4'd3,
   DIV_SEND=4'd4, DIV_WAIT=4'd5, DELTA=4'd6, MUL=4'd7,
   SUM=4'd8, BASE=4'd9, COMMIT=4'd10, FAN=4'd11, DONE=4'd12;
 reg [3:0] state;
 reg [191:0] a[0:MAX_VERTS-1], b[0:MAX_VERTS-1];
 reg use_a;
 reg [3:0] count,edge_idx,prev_index,produced,fan_idx;
 reg [2:0] plane;

 // The selection index is registered when advancing an edge, rather than
 // computed from count in the same cycle as the wide vertex mux and math.
 reg [191:0] prev_v,curr_v;
 function signed [63:0] distance;
  input [191:0] vertex;
  input [2:0] p;
  reg signed [63:0] x,y,z,w;
  begin
   x={{32{vertex[31]}},vertex[31:0]};
   y={{32{vertex[63]}},vertex[63:32]};
   z={{32{vertex[95]}},vertex[95:64]};
   w={{32{vertex[127]}},vertex[127:96]};
   case(p)
    0:distance=w+x;1:distance=w-x;
    2:distance=w+y;3:distance=w-y;
    4:distance=w+z;5:distance=w-z;
    default:distance=w-64'sd256;
   endcase
  end
 endfunction
 reg signed [63:0] dprev_r,dcurr_r,denom_r;
 reg pin_r,cin_r;
 wire [1:0] add_count=(pin_r&&cin_r)?2'd1:
                       ((pin_r||cin_r)?(cin_r?2'd2:2'd1):2'd0);
 wire [4:0] next_count={1'b0,produced}+{3'b0,add_count};

 // The old 128-bit expression was connected to a W=64 divider, and only
 // its low 64 bits were passed. Preserve that exact interface behavior.
 wire signed [63:0] div_num=dprev_r<<<16;
 wire div_in_ready,div_out_valid,div_zero;
 wire signed [63:0] short_t;
 nova_v1_stage9_divider #(.W(64)) ratio(
  .clk(clk),.rst_n(rst_n),.in_valid(state==DIV_SEND),
  .in_ready(div_in_ready),.numerator(div_num),.denominator(denom_r),
  .out_valid(div_out_valid),.out_ready(state==DIV_WAIT),
  .quotient(short_t),.divide_by_zero(div_zero));

 // Signed vertex delta fits in 33 bits. Split delta*Q16 into two native
 // narrow products: delta = signed_hi*65536 + unsigned_lo.
 // (delta*t)>>16 = signed_hi*t + (unsigned_lo*t>>16), exactly.
 reg [16:0] tq_reg;
 reg signed [32:0] delta[0:5];
 reg [32:0] prod_lo[0:5];
 reg signed [34:0] prod_hi[0:5];
 reg [31:0] frac[0:5];
 reg [191:0] cross_v;
 integer j;

 wire [191:0] final0=use_a?a[0]:b[0];
 wire [191:0] final1=use_a?a[fan_idx]:b[fan_idx];
 wire [191:0] final2=use_a?a[fan_idx+1'b1]:b[fan_idx+1'b1];
 assign in_ready=rst_n&&(state==IDLE);
 assign tri_valid=rst_n&&(state==FAN);
 assign tri_vertices={final2,final1,final0};
 assign tri_last=(fan_idx+2>=count);
 assign done_valid=rst_n&&(state==DONE);

 always @(posedge clk)begin
  if(!rst_n)begin
   state<=IDLE;use_a<=1'b1;count<=0;edge_idx<=0;
   prev_index<=0;produced<=0;fan_idx<=1;plane<=0;
   clip_error<=0;polygon_count<=0;
   prev_v<=0;curr_v<=0;dprev_r<=0;dcurr_r<=0;denom_r<=0;
   pin_r<=0;cin_r<=0;tq_reg<=0;cross_v<=0;
   // Temporary arithmetic arrays are intentionally not reset. They are
   // assigned unconditionally in their respective states before use.
  end else case(state)
   IDLE:if(in_valid&&in_ready)begin
    a[0]<=in_vertices[191:0];
    a[1]<=in_vertices[383:192];
    a[2]<=in_vertices[575:384];
    use_a<=1'b1;count<=3;plane<=0;
    edge_idx<=0;prev_index<=2;produced<=0;fan_idx<=1;
    clip_error<=0;polygon_count<=0;state<=FETCH;
   end
   FETCH:begin
    prev_v<=use_a?a[prev_index]:b[prev_index];
    curr_v<=use_a?a[edge_idx]:b[edge_idx];
    state<=DIST;
   end
   DIST:begin
    dprev_r<=distance(prev_v,plane);
    dcurr_r<=distance(curr_v,plane);
    state<=DECIDE;
   end
   DECIDE:begin
    pin_r<=(dprev_r>=0);
    cin_r<=(dcurr_r>=0);
    denom_r<=dprev_r-dcurr_r;
    if((dprev_r>=0)!=(dcurr_r>=0))state<=DIV_SEND;
    else state<=COMMIT;
   end
   DIV_SEND:if(div_in_ready)state<=DIV_WAIT;
   DIV_WAIT:if(div_out_valid)begin
    if(div_zero)clip_error<=1;
    // Signed Q16.16 clamp: 0 <= t <= 1.0, then keep 17 bits.
    // Avoid adjacent ternary/sized-literal tokens rejected by Quartus 24.1.
    if (short_t < 64'sd0)
      tq_reg <= 17'd0;
    else if (short_t > 64'sd65536)
      tq_reg <= 17'd65536;
    else
      tq_reg <= short_t[16:0];
    state<=DELTA;
   end
   DELTA:begin
    for(j=0;j<6;j=j+1)begin
     delta[j]<=$signed({curr_v[j*32+31],curr_v[j*32+:32]})
              -$signed({prev_v[j*32+31],prev_v[j*32+:32]});
    end
    state<=MUL;
   end
   MUL:begin
    for(j=0;j<6;j=j+1)begin
     prod_lo[j]<=$unsigned(delta[j][15:0])*$unsigned(tq_reg);
     prod_hi[j]<=$signed(delta[j][32:16])*$signed({1'b0,tq_reg});
    end
    state<=SUM;
   end
   SUM:begin
    for(j=0;j<6;j=j+1)
      frac[j]<=prod_hi[j][31:0]+{15'b0,prod_lo[j][32:16]};
    state<=BASE;
   end
   BASE:begin
    for(j=0;j<6;j=j+1)
      cross_v[j*32+:32]<=prev_v[j*32+:32]+frac[j];
    state<=COMMIT;
   end
   COMMIT:begin
    if(next_count>MAX_VERTS)clip_error<=1;
    if(pin_r&&cin_r)begin
      if(produced<MAX_VERTS)begin
        if(use_a)b[produced]<=curr_v;else a[produced]<=curr_v;
      end
    end else if(pin_r&&!cin_r)begin
      if(produced<MAX_VERTS)begin
        if(use_a)b[produced]<=cross_v;else a[produced]<=cross_v;
      end
    end else if(!pin_r&&cin_r)begin
      if(produced<MAX_VERTS)begin
        if(use_a)b[produced]<=cross_v;else a[produced]<=cross_v;
      end
      if(produced+1<MAX_VERTS)begin
        if(use_a)b[produced+1'b1]<=curr_v;else a[produced+1'b1]<=curr_v;
      end
    end
    if(edge_idx+1>=count)begin
      use_a<=!use_a;count<=next_count[3:0];polygon_count<=next_count[3:0];
      edge_idx<=0;prev_index<=next_count[3:0]-1'b1;produced<=0;
      if(next_count>MAX_VERTS || next_count<3)state<=DONE;
      else if(plane==6)begin fan_idx<=1;state<=FAN;end
      else begin plane<=plane+1'b1;state<=FETCH;end
    end else begin
      prev_index<=edge_idx;
      edge_idx<=edge_idx+1'b1;
      produced<=next_count[3:0];
      state<=FETCH;
    end
   end
   FAN:if(tri_valid&&tri_ready)begin
    if(tri_last)state<=DONE;
    else fan_idx<=fan_idx+1'b1;
   end
   DONE:if(done_ready)state<=IDLE;
   default:state<=IDLE;
  endcase
 end
endmodule
