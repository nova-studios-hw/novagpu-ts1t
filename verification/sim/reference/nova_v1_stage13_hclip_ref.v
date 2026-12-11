`timescale 1ns/1ps
// Stage9: homogeneous Sutherland-Hodgman clipping in signed Q16.16.
// Crossing-edge ratio is now computed by one shared signed iterative
// 128-bit divider. The previous combinational division is eliminated.
// One triangle -> 0..10 fan triangles (MAX_VERTS 12 polygon storage).
module nova_v1_stage8_hclip_stage13_ref #(parameter MAX_VERTS=12)(
 input wire clk,rst_n,input wire in_valid,output wire in_ready,
 input wire [575:0] in_vertices,
 output wire tri_valid,input wire tri_ready,
 output wire [575:0] tri_vertices,output wire tri_last,
 output wire done_valid,input wire done_ready,
 output reg clip_error,output reg [3:0] polygon_count
);
 localparam IDLE=3'd0,SCAN=3'd1,DIV_SEND=3'd2,DIV_WAIT=3'd3,
            FAN=3'd4,DONE=3'd5;
 reg [2:0] state;
 reg [191:0] a[0:MAX_VERTS-1],b[0:MAX_VERTS-1];
 reg use_a;
 reg [3:0] count,edge_idx,produced,fan_idx;
 reg [2:0] plane;
 wire [3:0] prev_idx=(edge_idx==0)?(count-1'b1):(edge_idx-1'b1);
 wire [191:0] prev=use_a?a[prev_idx]:b[prev_idx];
 wire [191:0] curr=use_a?a[edge_idx]:b[edge_idx];
 function signed [63:0] distance;
  input [191:0] vertex;input [2:0] p;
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
 wire signed [63:0] dprev=distance(prev,plane);
 wire signed [63:0] dcurr=distance(curr,plane);
 wire pin=dprev>=0,cin=dcurr>=0;
 wire crossing=(pin!=cin);
 wire [1:0] add_count=(pin&&cin)?2'd1:((pin||cin)?(cin?2'd2:2'd1):2'd0);
 wire [4:0] next_count={1'b0,produced}+add_count;
 wire signed [63:0] denom=dprev-dcurr;
 wire signed [127:0] num128=({{64{dprev[63]}},dprev}<<<16);
 wire signed [127:0] den128={{64{denom[63]}},denom};
 wire div_in_ready,div_out_valid,div_zero;
 wire signed [63:0] short_t;
 wire signed [127:0] t_pre={{64{short_t[63]}},short_t};
 nova_v1_stage9_divider #(.W(64)) ratio(
  .clk(clk),.rst_n(rst_n),.in_valid(state==DIV_SEND),
  .in_ready(div_in_ready),.numerator(num128),.denominator(den128),
  .out_valid(div_out_valid),.out_ready(state==DIV_WAIT),
  .quotient(short_t),.divide_by_zero(div_zero));
 wire signed [63:0] tclip=(t_pre<0)?64'sd0:
                 (t_pre > 128'sd65536 ? 64'sd65536 : t_pre[63:0]);
 function [31:0] interpolate;
  input [31:0] x0,x1;input [16:0] tq;
  reg signed [63:0] delta;
  reg signed [63:0] tmp;
  begin
   delta=$signed(x1)-$signed(x0);
   tmp=$signed(x0)+((delta*$signed({1'b0,tq}))>>>16);
   interpolate=tmp[31:0];
  end
 endfunction
 function [191:0] interp_vertex;
  input [191:0] v0,v1;input [16:0] tq;
  integer j;
  begin
    interp_vertex=0;
    for(j=0;j<6;j=j+1)
      interp_vertex[j*32+:32]=interpolate(v0[j*32+:32],v1[j*32+:32],tq);
  end
 endfunction
 wire [191:0] cross_vertex=interp_vertex(prev,curr,tclip[16:0]);
 wire [191:0] final0=use_a?a[0]:b[0];
 wire [191:0] final1=use_a?a[fan_idx]:b[fan_idx];
 wire [191:0] final2=use_a?a[fan_idx+1'b1]:b[fan_idx+1'b1];
 assign in_ready=rst_n&&state==IDLE;
 assign tri_valid=rst_n&&state==FAN;
 assign tri_vertices={final2,final1,final0};
 assign tri_last=(fan_idx+2>=count);
 assign done_valid=rst_n&&state==DONE;
 // Common edge advancement for either a same-side edge (no divider)
 // or a crossing edge after the divider response.
 task advance_edge;
  begin
    if(next_count>MAX_VERTS)clip_error<=1;
    if(pin&&cin)begin
      if(produced<MAX_VERTS)begin
        if(use_a)b[produced]<=curr;else a[produced]<=curr;
      end
    end else if(pin&&!cin)begin
      if(produced<MAX_VERTS)begin
        if(use_a)b[produced]<=cross_vertex;else a[produced]<=cross_vertex;
      end
    end else if(!pin&&cin)begin
      if(produced<MAX_VERTS)begin
        if(use_a)b[produced]<=cross_vertex;else a[produced]<=cross_vertex;
      end
      if(produced+1<MAX_VERTS)begin
        if(use_a)b[produced+1'b1]<=curr;else a[produced+1'b1]<=curr;
      end
    end
    if(edge_idx+1>=count)begin
      use_a<=!use_a;count<=next_count[3:0];polygon_count<=next_count[3:0];
      edge_idx<=0;produced<=0;
      if(next_count>MAX_VERTS || next_count<3)state<=DONE;
      else if(plane==6)begin fan_idx<=1;state<=FAN;end
      else begin plane<=plane+1'b1;state<=SCAN;end
    end else begin
      edge_idx<=edge_idx+1'b1;produced<=next_count[3:0];state<=SCAN;
    end
  end
 endtask
 always @(posedge clk)begin
  if(!rst_n)begin
   state<=IDLE;use_a<=1;count<=0;edge_idx<=0;produced<=0;
   fan_idx<=1;plane<=0;clip_error<=0;polygon_count<=0;
  end else case(state)
   IDLE:if(in_valid&&in_ready)begin
    a[0]<=in_vertices[191:0];a[1]<=in_vertices[383:192];
    a[2]<=in_vertices[575:384];
    use_a<=1;count<=3;plane<=0;edge_idx<=0;produced<=0;
    fan_idx<=1;clip_error<=0;polygon_count<=0;state<=SCAN;
   end
   SCAN:if(crossing)state<=DIV_SEND;
        else advance_edge();
   DIV_SEND:if(div_in_ready)state<=DIV_WAIT;
   DIV_WAIT:if(div_out_valid)begin
      if(div_zero)clip_error<=1;
      advance_edge();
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
