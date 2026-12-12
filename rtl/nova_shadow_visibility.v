`timescale 1ns/1ps
// Directional-light TTU for the cube scene. Project onto two invariants
// of direction (1,3,-1). Test both windings; ignore zero-area projections.
// All coordinates of the cube are above the receiver and within max_t.
module nova_shadow_visibility(input wire clk,rst_n,clear_valid,output wire clear_ready,
 input wire load_valid,output wire load_ready,input wire [3:0] load_index,input wire [143:0] load_vertices,
 input wire ray_valid,output wire ray_ready,input wire signed [15:0] origin_x,origin_y,origin_z,
 input wire signed [15:0] dir_x,dir_y,dir_z,input wire [15:0] max_t,
 output wire result_valid,input wire result_ready,output reg result_hit,result_error);
 localparam IDLE=0, SELECT_EDGE=1, DIFF=2, MUL=3, SIGN_TEST=4, CHECK=5, RESP=6;
 reg [2:0] state;
 reg [11:0] live;
 reg signed [15:0] u[0:35],v[0:35];
 reg [5:0] base;
 reg [1:0] edge_id;
 reg signed [15:0] ru,rv,au,av,bu,bv;
 reg signed [16:0] du,dv,qu,qv;
 reg signed [33:0] lhs,rhs;
 reg pos,neg;
 reg [3:0] tri_id;
 reg invalid_scene;
 integer i;
 wire [5:0] load_base={load_index,1'b0}+load_index;
 assign clear_ready=rst_n && state==IDLE;
 assign load_ready=clear_ready && !clear_valid;
 assign ray_ready=load_ready && !load_valid;
 assign result_valid=rst_n && state==RESP;
 always @(posedge clk)begin
  if(!rst_n)begin state<=IDLE;live<=0;invalid_scene<=0;result_hit<=0;result_error<=0;end
  else case(state)
   IDLE:if(clear_valid)begin live<=0;invalid_scene<=0;end
    else if(load_valid && load_index<12)begin
     live[load_index]<=1;
     for(i=0;i<3;i=i+1)begin
      u[load_base+i]<=$signed(load_vertices[i*48+:16])+$signed(load_vertices[i*48+32+:16]);
      v[load_base+i]<=3*$signed(load_vertices[i*48+:16])-$signed(load_vertices[i*48+16+:16]);
      if($signed(load_vertices[i*48+16+:16])<=-77 || $signed(load_vertices[i*48+16+:16])>307)invalid_scene<=1;
     end
    end else if(ray_valid)begin
     ru<=origin_x+origin_z;rv<=3*origin_x-origin_y;
     tri_id<=0;base<=0;edge_id<=0;pos<=0;neg<=0;result_hit<=0;
     result_error<=invalid_scene || origin_y!=-77 || max_t!=128 || dir_x!=1 || dir_y!=3 || dir_z!=-1;
     state<=SELECT_EDGE;
    end
   SELECT_EDGE:begin
    au<=u[base+edge_id];av<=v[base+edge_id];
    bu<=u[base+(edge_id==2?0:edge_id+1)];bv<=v[base+(edge_id==2?0:edge_id+1)];
    state<=DIFF;
   end
   DIFF:begin du<=bu-au;dv<=bv-av;qu<=ru-au;qv<=rv-av;state<=MUL;end
   MUL:begin lhs<=du*qv;rhs<=dv*qu;state<=SIGN_TEST;end
   SIGN_TEST:begin pos<=pos || lhs>rhs;neg<=neg || lhs<rhs;
    if(edge_id==2)state<=CHECK;
    else begin edge_id<=edge_id+1'b1;state<=SELECT_EDGE;end end
   CHECK:if(live[tri_id] && (pos^neg))begin result_hit<=1;state<=RESP;end
    else if(tri_id==11)state<=RESP;
    else begin tri_id<=tri_id+1'b1;base<=base+3;edge_id<=0;pos<=0;neg<=0;state<=SELECT_EDGE;end
   RESP:if(result_ready)state<=IDLE;
  endcase
 end
endmodule
