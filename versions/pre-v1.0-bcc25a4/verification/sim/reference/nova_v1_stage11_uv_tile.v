`timescale 1ns/1ps
// Stage10 tile rewrite: stream 256 fragment positions through pipelined
// reciprocal UV/Z engine, accepting one position per clock under no stall.
// Stage9 serialized every pixel behind three 96-bit iterative divisions.
// The tile Z/color SRAM still enforces read-modify-write of one result/cycle.
// Framebuffer export remains a separate bottleneck (one pixel/handshake).
module nova_v1_stage11_uv_tile_ref(
 input wire clk,rst_n,
 input wire profile_standard,
 input wire neon_enable,tri_ground,shadow_enable,shadow_hit,
 input wire [4:0] neon_red_bias,neon_blue_bias,
 input wire [5:0] neon_green_bias,
 input wire begin_valid,output wire begin_ready,input wire [5:0] tile_x,tile_y,
 input wire tri_valid,output wire tri_ready,input wire [423:0] tri_data,
 input wire finish_valid,output wire finish_ready,
 input wire tex_valid,output wire tex_ready,
 input wire [3:0] tex_u,tex_v,input wire [15:0] tex_rgb565,
 output wire pixel_valid,input wire pixel_ready,
 output wire [9:0] pixel_x,output wire [8:0] pixel_y,
 output wire [15:0] pixel_color,pixel_z,
 output wire pixel_in_bounds,pixel_last,
 output wire idle,output reg tile_done,
 output reg [31:0] fragments_tested,fragments_passed
);
 localparam IDLE=3'd0,CLEAR=3'd1,READY=3'd2,SETUP=3'd3,
            DRAW=3'd4,DRAIN=3'd5,EXPORT=3'd6;
 reg [2:0] state;
 reg [7:0] idx;
 reg [8:0] issued,completed;
 reg [3:0] sample_x,sample_y,bbox_x0,bbox_x1,bbox_y1;
 reg [5:0] tx,ty;
 reg profile;
 reg [423:0] active;
 reg active_ground;
 reg [15:0] colmem[0:255],zmem[0:255];
 reg texvalid[0:255];
 reg [15:0] texmem[0:255];
 integer k;
 wire [10:0] sx={1'b0,tx,4'd0}+{7'd0,sample_x};
 wire [9:0] sy={ty,4'd0}+{6'd0,sample_y};
 wire [7:0] sample_idx={sample_y,sample_x};
 wire cfg_ready,pix_ready,done_valid;
 wire [7:0] rindex;
 wire [10:0] result_sx={1'b0,tx,4'd0}+{7'd0,rindex[3:0]};
 wire [9:0] result_sy={ty,4'd0}+{6'd0,rindex[7:4]};
 wire coverage_flag,degen;
 wire signed [31:0] uq,vq;
 wire [15:0] frag_z;
 wire [3:0] tu,tv;
 nova_v1_stage10_uv_pipe interp(
  .clk(clk),.rst_n(rst_n),
  .cfg_valid(state==SETUP),.cfg_ready(cfg_ready),.cfg_triangle(active),
  .pix_valid(state==DRAW),.pix_ready(pix_ready),
  .pix_x(sx),.pix_y(sy),.pix_index(sample_idx),
  .result_valid(done_valid),.result_ready(state==DRAW||state==DRAIN),
  .result_index(rindex),.result_covered(coverage_flag),
  .result_degenerate(degen),
  .result_u_q16(uq),.result_v_q16(vq),.result_z16(frag_z),
  .result_tex_u(tu),.result_tex_v(tv));
 // Per-triangle pixel bounding box clipped to the active 16x16 tile.
 // Unlike Stage10, the expensive UV pipeline never sees pixels outside it.
 function [11:0] min3;
  input [11:0] a,b,c;
  begin min3=(a<b?a:b)<c?(a<b?a:b):c;end
 endfunction
 function [11:0] max3;
  input [11:0] a,b,c;
  begin max3=(a>b?a:b)>c?(a>b?a:b):c;end
 endfunction
 wire [11:0] min_x=min3(tri_data[11:0],tri_data[35:24],tri_data[59:48]);
 wire [11:0] max_x=max3(tri_data[11:0],tri_data[35:24],tri_data[59:48]);
 wire [11:0] min_y=min3(tri_data[23:12],tri_data[47:36],tri_data[71:60]);
 wire [11:0] max_y=max3(tri_data[23:12],tri_data[47:36],tri_data[71:60]);
 wire [11:0] tile_left={tx,4'b0000},tile_top={ty,4'b0000};
 wire bbox_empty=min_x>tile_left+12'd15||max_x<tile_left||
                 min_y>tile_top+12'd15||max_y<tile_top;
 wire [3:0] bb_xmin=(min_x<tile_left)?4'd0:(min_x-tile_left);
 wire [3:0] bb_xmax=(max_x>tile_left+12'd15)?4'd15:(max_x-tile_left);
 wire [3:0] bb_ymin=(min_y<tile_top)?4'd0:(min_y-tile_top);
 wire [3:0] bb_ymax=(max_y>tile_top+12'd15)?4'd15:(max_y-tile_top);
 wire [7:0] texaddr={tv,tu};
 wire [15:0] checker_color=(tu[2]^tv[2])?16'h07ff:16'hf81f;
 wire [15:0] texel=texvalid[texaddr]?texmem[texaddr]:checker_color;
 wire [15:0] base=active[423:408];
 wire [9:0] redprod=texel[15:11]*base[15:11];
 wire [11:0] greenprod=texel[10:5]*base[10:5];
 wire [9:0] blueprod=texel[4:0]*base[4:0];
 wire [4:0] sr=(redprod+10'd15)/10'd31;
 wire [5:0] sg=(greenprod+12'd31)/12'd63;
 wire [4:0] sb=(blueprod+10'd15)/10'd31;
 wire [15:0] base_shaded={sr,sg,sb};
 // Material tag comes from triangle data, never from pixel color.
 // A completed TTU host query provides coarse scene-level shadow status;
 // this is NOT yet per-fragment physically correct ray-traced shading.
 wire [15:0] shaded=(active_ground&&shadow_enable&&shadow_hit)?
     {1'b0,base_shaded[15:12],1'b0,base_shaded[10:6],
      1'b0,base_shaded[4:1]}:base_shaded;
 wire accept_result=done_valid && (state==DRAW||state==DRAIN);
 assign idle=(state==IDLE);
 assign begin_ready=rst_n&&state==IDLE;
 assign tri_ready=rst_n&&state==READY;
 assign finish_ready=rst_n&&state==READY;
 assign tex_ready=rst_n&&state==IDLE;
 assign pixel_valid=rst_n&&state==EXPORT;
 assign pixel_x={tx,4'd0}+{6'd0,idx[3:0]};
 assign pixel_y={ty,4'd0}+{5'd0,idx[7:4]};
 assign pixel_in_bounds=pixel_x<(profile?10'd640:10'd320) &&
                        pixel_y<(profile?9'd480:9'd180);
 // Compact NEON batch path: 128 physical RGB565 cells share one tile
 // color/depth store. They postprocess one half-tile concurrently; the
 // single-word DDR writer still drains one pixel per handshake.
 wire [4095:0] simd_input,simd_output;
 genvar lane_i;
 generate for(lane_i=0;lane_i<128;lane_i=lane_i+1)begin: neon_tile_pack
  wire [7:0] address = idx[7] ? (lane_i+128) : lane_i;
  assign simd_input[32*lane_i+:32]={zmem[address],colmem[address]};
 end endgenerate
 nova_v1_neon_simd128 neon128 (
  .words_in(simd_input),.active_in({128{1'b1}}),
  .red_bias(neon_red_bias),.green_bias(neon_green_bias),
  .blue_bias(neon_blue_bias),.words_out(simd_output)
 );
 assign pixel_color=neon_enable?simd_output[32*idx[6:0]+:16]:colmem[idx];
 assign pixel_z=zmem[idx];
 assign pixel_last=(idx==8'hff);
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin
   state<=IDLE;idx<=0;issued<=0;completed<=0;
   tx<=0;ty<=0;profile<=0;active<=0;active_ground<=0;
   sample_x<=0;sample_y<=0;bbox_x0<=0;bbox_x1<=0;bbox_y1<=0;
   tile_done<=0;fragments_tested<=0;fragments_passed<=0;
   for(k=0;k<256;k=k+1)texvalid[k]<=0;
  end else begin
   tile_done<=0;
   if(tex_valid&&tex_ready)begin
    texmem[{tex_v,tex_u}]<=tex_rgb565;
    texvalid[{tex_v,tex_u}]<=1;
   end
   if(accept_result)begin
    completed<=completed+1'b1;
    if(coverage_flag&&!degen &&
       result_sx<(profile?11'd640:11'd320) &&
       result_sy<(profile?10'd480:10'd180))begin
     fragments_tested<=fragments_tested+1'b1;
     if(frag_z<zmem[rindex])begin
      colmem[rindex]<=shaded;
      zmem[rindex]<=frag_z;
      fragments_passed<=fragments_passed+1'b1;
     end
    end
   end
   case(state)
    IDLE:if(begin_valid&&begin_ready)begin
     tx<=tile_x;ty<=tile_y;profile<=profile_standard;
     idx<=0;state<=CLEAR;
    end
    CLEAR:begin
     colmem[idx]<=0;zmem[idx]<=16'hffff;
     if(idx==8'hff)begin idx<=0;state<=READY;end
     else idx<=idx+1'b1;
    end
    READY:if(tri_valid&&tri_ready)begin
     active<=tri_data;active_ground<=tri_ground;issued<=0;completed<=0;
     sample_x<=bb_xmin;sample_y<=bb_ymin;
     bbox_x0<=bb_xmin;bbox_x1<=bb_xmax;bbox_y1<=bb_ymax;
     state<=bbox_empty?READY:SETUP;
    end else if(finish_valid&&finish_ready)begin idx<=0;state<=EXPORT;end
    SETUP:if(cfg_ready)state<=DRAW;
    DRAW:if(pix_ready)begin
     issued<=issued+1'b1;
     if(sample_x==bbox_x1)begin
       sample_x<=bbox_x0;
       if(sample_y==bbox_y1)state<=DRAIN;
       else sample_y<=sample_y+1'b1;
     end else sample_x<=sample_x+1'b1;
    end
    DRAIN:if(completed==issued)state<=READY;
    EXPORT:if(pixel_valid&&pixel_ready)begin
     if(idx==8'hff)begin idx<=0;state<=IDLE;tile_done<=1;end
     else idx<=idx+1'b1;
    end
    default:state<=IDLE;
   endcase
  end
 end
endmodule
