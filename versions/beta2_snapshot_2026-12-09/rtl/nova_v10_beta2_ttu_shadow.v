`timescale 1ns/1ps
// Beta-2 TTU: real 3D Moller-Trumbore ray/triangle intersection.
// Each of 40x7 screen-floor samples casts a directional ray against the
// twelve triangles of the rotating cube. The shader reads a coarse 8x8
// mask and projects it onto the checkered ground at 320x180 resolution.
// This is bounded coarse ray-traced HARD SHADOW, not general path tracing,
// reflection, or a 128-ray/clock engine. Single serial, shared TTU ALU.
// Coordinates/vertex arrays are signed 12-bit scene units in {z,y,x}.
// ROM stores ground sample (z,x), preserving the inverse-perspective map.
module nova_v10_beta2_ttu_shadow(
 input wire clk,rst_n,start,
 input wire [287:0] cube_vertices,
 input wire lookup_req,
 input wire [8:0] lookup_x,
 input wire [7:0] lookup_y,
 output reg lookup_hit,
 output wire ready,
 output reg done,fault,
 output reg [31:0] rays_traced,triangles_tested,shadow_samples
);
 localparam IDLE=3'd0,ORIGIN=3'd1,PREP=3'd2,
            REQ=3'd3,WAIT_RSP=3'd4,NEXT=3'd5,ERROR=3'd6;
 reg [2:0] state;
 reg [9:0] sample_idx;
 reg [5:0] grid_x;
 reg [3:0] grid_y;
 reg [3:0] tri_idx;
 reg [23:0] sample_origin;
 reg [35:0] tri_a,tri_b,tri_c;
 reg [23:0] ground_rom[0:279];
 reg shadow_mask[0:279];
 // Filename is relative to the active .qpf directory (boards/fpga_vision).
 // The Beta-2 QA runner simulates from that same directory.
 initial $readmemh("beta2_ground_origins.hex",ground_rom);
 reg [3:0] ia,ib,ic;
 always @* begin
  case(tri_idx)
   4'd0:begin ia=2;ib=3;ic=7;end
   4'd1:begin ia=2;ib=7;ic=6;end
   4'd2:begin ia=1;ib=0;ic=4;end
   4'd3:begin ia=1;ib=4;ic=5;end
   4'd4:begin ia=3;ib=1;ic=5;end
   4'd5:begin ia=3;ib=5;ic=7;end
   4'd6:begin ia=0;ib=2;ic=6;end
   4'd7:begin ia=0;ib=6;ic=4;end
   4'd8:begin ia=6;ib=7;ic=5;end
   4'd9:begin ia=6;ib=5;ic=4;end
   4'd10:begin ia=0;ib=1;ic=3;end
   4'd11:begin ia=0;ib=3;ic=2;end
   default:begin ia=0;ib=0;ic=0;end
  endcase
 end
 wire [35:0] selected_a=cube_vertices[ia*36+:36];
 wire [35:0] selected_b=cube_vertices[ib*36+:36];
 wire [35:0] selected_c=cube_vertices[ic*36+:36];
 // Face Lambert stage uses (+96,+200,-100), same directional light here.
 wire [35:0] ray_origin={sample_origin[23:12],12'hEE8,sample_origin[11:0]}; // Y=-280
 wire [35:0] ray_dir={12'hF9C,12'd200,12'd96}; // Z=-100, Y=+200, X=+96
 wire tri_ready,tri_valid,tri_hit;
 wire [43:0] t_num,u_num,v_num,den;
 ttu_triangle #(.PIPE_MUL(1)) intersection(
   .clk(clk),.rst_n(rst_n),.req_valid(state==REQ),.req_ready(tri_ready),
   .origin(ray_origin),.direction(ray_dir),
   .v0(tri_a),.v1(tri_b),.v2(tri_c),
   .rsp_valid(tri_valid),.rsp_ready(state==WAIT_RSP),.hit(tri_hit),
   .t_num(t_num),.u_num(u_num),.v_num(v_num),.den(den)
 );
 assign ready=rst_n && state==IDLE && !fault;
 wire [7:0] y_relative=lookup_y-8'd126;
 wire [5:0] y_tile=y_relative[7:3];
 wire [9:0] lookup_addr=(y_tile<<5)+(y_tile<<3)+{5'd0,lookup_x[8:3]};
 always @(posedge clk) begin
  if(!rst_n)lookup_hit<=0;
  else if(lookup_req)begin
   if(lookup_x<9'd320 && lookup_y>=8'd126 && lookup_y<8'd180)
    lookup_hit<=shadow_mask[lookup_addr];
   else lookup_hit<=0;
  end
 end
 reg [23:0] watchdog;
 always @(posedge clk)begin
  if(!rst_n)begin
   state<=IDLE;sample_idx<=0;grid_x<=0;grid_y<=0;tri_idx<=0;
   sample_origin<=0;tri_a<=0;tri_b<=0;tri_c<=0;
   done<=0;fault<=0;rays_traced<=0;triangles_tested<=0;
   shadow_samples<=0;watchdog<=0;
  end else begin
   done<=0;
   if(state!=IDLE && state!=ERROR)watchdog<=watchdog+1'b1;
   if(watchdog>24'd8000000 && state!=IDLE)begin fault<=1;state<=ERROR;end
   else case(state)
    IDLE:if(start && ready)begin
      sample_idx<=0;grid_x<=0;grid_y<=0;tri_idx<=0;
      rays_traced<=0;triangles_tested<=0;shadow_samples<=0;
      watchdog<=0;state<=ORIGIN;
    end
    ORIGIN:begin sample_origin<=ground_rom[sample_idx];tri_idx<=0;state<=PREP;end
    PREP:begin
      tri_a<=selected_a;tri_b<=selected_b;tri_c<=selected_c;
      state<=REQ;
    end
    REQ:if(tri_ready)begin
      triangles_tested<=triangles_tested+1'b1;
      state<=WAIT_RSP;
    end
    WAIT_RSP:if(tri_valid)begin
      if(tri_hit)begin
       shadow_mask[sample_idx]<=1'b1;
       shadow_samples<=shadow_samples+1'b1;
       state<=NEXT;
      end else if(tri_idx==4'd11)begin
       shadow_mask[sample_idx]<=1'b0;
       state<=NEXT;
      end else begin tri_idx<=tri_idx+1'b1;state<=PREP;end
    end
    NEXT:begin
      rays_traced<=rays_traced+1'b1;
      if(sample_idx==10'd279)begin done<=1;state<=IDLE;end
      else begin
       sample_idx<=sample_idx+1'b1;
       if(grid_x==6'd39)begin grid_x<=0;grid_y<=grid_y+1'b1;end
       else grid_x<=grid_x+1'b1;
       state<=ORIGIN;
      end
    end
    ERROR:state<=ERROR;
    default:begin fault<=1;state<=ERROR;end
   endcase
  end
 end
endmodule
