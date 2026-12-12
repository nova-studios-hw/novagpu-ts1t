`timescale 1ns/1ps
// Stage10 tile rewrite: stream 256 fragment positions through pipelined
// reciprocal UV/Z engine, accepting one position per clock under no stall.
// Stage9 serialized every pixel behind three 96-bit iterative divisions.
// The tile Z/color storage is now updated by a registered pixel-commit path.
// Framebuffer export remains a separate bottleneck (one pixel/handshake).
module nova_v1_stage8_uv_tile #(parameter REGISTERED_SHADOW=0)(
 output wire [10:0] shadow_x,output wire [9:0] shadow_y,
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
 localparam IDLE=4'd0,CLEAR=4'd1,READY=4'd2,SETUP=4'd3,
            DRAW=4'd4,DRAIN=4'd5,EXPORT=4'd6,
            BBOX_MINMAX=4'd7,BBOX_APPLY=4'd8,EXPORT_PREP=4'd9,
            EXPORT_BANK0=4'd10,EXPORT_BANK1=4'd11,EXPORT_GROUP=4'd12;
 reg [3:0] state;
 reg [7:0] idx;
 reg [8:0] issued,completed;
 // A true flag is sampled only inside DRAIN after the final issue.
 // No new fragment can be issued while draining.
 reg drained_q;
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)drained_q<=0;
  else drained_q<=(state==DRAIN) && (completed==issued&&!tpre_valid&&!t0_valid&&!t1_valid&&!t2_valid&&!t3_valid);
 end
 reg [3:0] sample_x,sample_y,bbox_x0,bbox_x1,bbox_y1;
 reg [5:0] tx,ty;
 reg profile;
 reg [423:0] active;
 reg [11:0] min_x_q,max_x_q,min_y_q,max_y_q;
 reg [15:0] export_color_q,export_z_q;
 reg active_ground;
 reg [15:0] colmem[0:255],zmem[0:255];
 reg texvalid[0:255];
 reg [15:0] texmem[0:255];
 integer k,bank_i;
 wire [10:0] sx={1'b0,tx,4'd0}+{7'd0,sample_x};
 wire [9:0] sy={ty,4'd0}+{6'd0,sample_y};
 wire [7:0] sample_idx={sample_y,sample_x};
 wire cfg_ready,pix_ready,done_valid;
 wire [7:0] rindex;
 wire [10:0] result_sx={1'b0,tx,4'd0}+{7'd0,rindex[3:0]};
 assign shadow_x=result_sx;
 wire [9:0] result_sy={ty,4'd0}+{6'd0,rindex[7:4]};
 assign shadow_y=result_sy;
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
 // 3 steps: latch the full 424-bit triangle at READY; reduce its four
 // 12-bit extrema in BBOX_MINMAX; clip to the tile in BBOX_APPLY.
 // No BRAM -> min3/max3 -> crop -> register path remains.
 wire bbox_empty=min_x_q[11:4]>{2'b0,tx}||max_x_q[11:4]<{2'b0,tx}||
                 min_y_q[11:4]>{2'b0,ty}||max_y_q[11:4]<{2'b0,ty};
 wire [3:0] bb_xmin=(min_x_q[11:4]<{2'b0,tx})?4'd0:min_x_q[3:0];
 wire [3:0] bb_xmax=(max_x_q[11:4]>{2'b0,tx})?4'd15:max_x_q[3:0];
 wire [3:0] bb_ymin=(min_y_q[11:4]<{2'b0,ty})?4'd0:min_y_q[3:0];
 wire [3:0] bb_ymax=(max_y_q[11:4]>{2'b0,ty})?4'd15:max_y_q[3:0];
 // STAGE12 TIMING REPAIR.  Do not combine a dynamic texture read,
 // three color products, normalization, a Z test, and the 256-word
 // register-file write decoder into the same gpu_clk cycle.
 // Stage T0: synchronous texture/depth sampling with stable transaction tags.
 // Stage T1: RGB565 component products.
 // Stage T2: exact constant-divisor normalization / shadow; register color.
 // Stage T3: register Z comparison and commit intent.
 // Stage T4: write color/depth to the 256-word tile store.
 // A triangle cannot be replaced before ALL pipeline stages drain;
 // this also ensures that a later triangle observes the last Z update.
 wire [7:0] texaddr={tv,tu};
 wire [15:0] checker_color=(tu[2]^tv[2])?16'h07ff:16'hf81f;
 wire accept_result=done_valid && (state==DRAW||state==DRAIN);
 wire in_render_bounds=result_sx<(profile?11'd640:11'd320) &&
                       result_sy<(profile?10'd480:10'd180);
 reg tpre_valid,t0_valid,t1_valid,t2_valid,t3_valid;
 reg [7:0] tpre_idx,tpre_texaddr;
 reg [15:0] tpre_z,tpre_base,tpre_checker;
 reg tpre_covered,tpre_shadow;
 reg [7:0] t0_idx,t1_idx,t2_idx;
 reg [15:0] t0_z,t1_z,t2_z;
 reg [15:0] t0_old_z,t1_old_z,t2_old_z;
 reg t0_covered,t1_covered,t2_covered;
 reg t0_shadow,t1_shadow;
 reg [15:0] t0_texel,t0_base;
 reg [9:0] t1_red_product,t1_blue_product;
 reg [11:0] t1_green_product;
 reg [15:0] t2_color;
 reg t3_pass;
 reg [7:0] t3_idx;
 reg [15:0] t3_z,t3_color;
 // These constants are exact for the bounded RGB565 products, not
 // approximate reciprocal shading: (p+15)/31 = ((p+15)*529)>>14,
 // (p+31)/63 = ((p+31)*4162)>>18.
 // 529=(1<<9)+(1<<4)+1; 4162=(1<<12)+(1<<6)+(1<<1).
 wire [10:0] r_round={1'b0,t1_red_product}+11'd15;
 wire [10:0] b_round={1'b0,t1_blue_product}+11'd15;
 wire [12:0] g_round={1'b0,t1_green_product}+13'd31;
 wire [21:0] r_scaled=({11'd0,r_round}<<9)+
                       ({11'd0,r_round}<<4)+{11'd0,r_round};
 wire [21:0] b_scaled=({11'd0,b_round}<<9)+
                       ({11'd0,b_round}<<4)+{11'd0,b_round};
 wire [25:0] g_scaled=({13'd0,g_round}<<12)+
                       ({13'd0,g_round}<<6)+({13'd0,g_round}<<1);
 wire [15:0] t1_color_normal={r_scaled[18:14],
                              g_scaled[23:18],b_scaled[18:14]};
 // Material bit is sampled with the fragment, independent of color.
 wire [15:0] t1_color_shaded=t1_shadow?
    {1'b0,t1_color_normal[15:12],1'b0,t1_color_normal[10:6],
     1'b0,t1_color_normal[4:1]}:t1_color_normal;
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
 // STAGE15 TIMING REPAIR: registered half-tile snapshots + grouped export.
 // Stage14S sent idx[7] into 128 dynamic tile-memory reads, 128 NEON
 // postprocessors and a 128:1 color mux in ONE period. Quartus showed
 // fanout 10516 and 9.953ns of routing on that path (-0.455ns setup).
 // Capture each 128-pixel half at the bank boundary (two snapshots per
 // tile), independent of idx. Each of the same 128 NEON cells continues to
 // process a lane in parallel, but data is now driven by stable registers.
 // Capture 8 locally selected colors, then use a short 8:1 final selection.
 // No false paths, no clock reduction, no pixel loss on writer backpressure.
 reg [15:0] neon_bank_q[0:127];
 reg [15:0] export_group_q[0:7];
 reg [15:0] export_group_z_q[0:7];
 wire [4095:0] simd_input,simd_output;
 wire [3:0] next_export_low=idx[3:0]+4'd1;
 wire [15:0] export_group_data[0:7];
 wire [15:0] export_group_z_data[0:7];
 wire [15:0] export_group_next[0:7];
 wire [15:0] export_group_z_next[0:7];
 genvar lane_i,group_i,word_i;
 generate for(lane_i=0;lane_i<128;lane_i=lane_i+1)begin: neon_tile_pack
  // Upper half of SIMD word is not used here: Z remains in zmem and
  // is sampled once per pixel in EXPORT_GROUP. Eliminate 2k needless wires.
  assign simd_input[32*lane_i+:32]={16'd0,neon_bank_q[lane_i]};
 end endgenerate
 nova_v1_neon_simd128 neon128 (
  .words_in(simd_input),.active_in({128{1'b1}}),
  .red_bias(neon_red_bias),.green_bias(neon_green_bias),
  .blue_bias(neon_blue_bias),.words_out(simd_output)
 );
 generate for(group_i=0;group_i<8;group_i=group_i+1)begin: export_groups
  wire [255:0] rgb_group;
  wire [255:0] raw_group;
  wire [255:0] z_low_group,z_high_group;
  for(word_i=0;word_i<16;word_i=word_i+1)begin: grp_word
   assign rgb_group[word_i*16+:16]=simd_output[32*(group_i*16+word_i)+:16];
   assign raw_group[word_i*16+:16]=neon_bank_q[group_i*16+word_i];
   assign z_low_group[word_i*16+:16]=zmem[group_i*16+word_i];
   assign z_high_group[word_i*16+:16]=zmem[128+group_i*16+word_i];
  end
  wire [15:0] rgb_selected=rgb_group[16*idx[3:0]+:16];
  wire [15:0] raw_selected=raw_group[16*idx[3:0]+:16];
  assign export_group_data[group_i]=neon_enable?rgb_selected:raw_selected;
  assign export_group_z_data[group_i]=idx[7]?
      z_high_group[16*idx[3:0]+:16]:z_low_group[16*idx[3:0]+:16];
  // The next pixel's group is prepared on the CURRENT pixel handshake.
  // This overlaps stages and preserves 14S's minimum 2 cycles per pixel.
  assign export_group_next[group_i]=neon_enable?
      rgb_group[16*next_export_low+:16]:raw_group[16*next_export_low+:16];
  assign export_group_z_next[group_i]=idx[7]?
      z_high_group[16*next_export_low+:16]:z_low_group[16*next_export_low+:16];
 end endgenerate
 assign pixel_color=export_group_q[idx[6:4]];
 assign pixel_z=export_group_z_q[idx[6:4]];
 assign pixel_last=(idx==8'hff);
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin
   state<=IDLE;idx<=0;issued<=0;completed<=0;
   tpre_valid<=0;t0_valid<=0;t1_valid<=0;t2_valid<=0;t3_valid<=0;
   tx<=0;ty<=0;profile<=0;active<=0;active_ground<=0;
   min_x_q<=0;max_x_q<=0;min_y_q<=0;max_y_q<=0;
   export_color_q<=0;export_z_q<=0;
   sample_x<=0;sample_y<=0;bbox_x0<=0;bbox_x1<=0;bbox_y1<=0;
   tile_done<=0;fragments_tested<=0;fragments_passed<=0;
   for(k=0;k<256;k=k+1)texvalid[k]<=0;
  end else begin
   tile_done<=0;
   if(tex_valid&&tex_ready)begin
    texmem[{tex_v,tex_u}]<=tex_rgb565;
    texvalid[{tex_v,tex_u}]<=1;
   end
   // A fixed-throughput, four-register pipeline with no data loss:
   // acceptance can be every cycle, and each accepted result is committed
   // at most once. The upstream interface has no backpressure in DRAW/DRAIN.
   tpre_valid<=accept_result;
   t0_valid<=tpre_valid;
   t1_valid<=t0_valid;
   t2_valid<=t1_valid;
   t3_valid<=t2_valid;
   if(accept_result)begin
    completed<=completed+1'b1;
    tpre_idx<=rindex;
    tpre_z<=frag_z;
    tpre_covered<=coverage_flag&&!degen&&in_render_bounds;
    tpre_texaddr<=texaddr;
    tpre_checker<=checker_color;
    tpre_base<=active[423:408];
    tpre_shadow<=active_ground&&shadow_enable&&(REGISTERED_SHADOW || shadow_hit);
    if(coverage_flag&&!degen&&in_render_bounds)
     fragments_tested<=fragments_tested+1'b1;
   end
   // Registered texture address prevents the UV barrel->RAM read path.
   if(tpre_valid)begin
    t0_idx<=tpre_idx;
    t0_z<=tpre_z;
    t0_old_z<=zmem[tpre_idx];
    t0_covered<=tpre_covered;
    t0_texel<=texvalid[tpre_texaddr]?texmem[tpre_texaddr]:tpre_checker;
    t0_base<=tpre_base;
    t0_shadow<=tpre_shadow && (!REGISTERED_SHADOW || shadow_hit);
   end
   if(t0_valid)begin
    t1_idx<=t0_idx;t1_z<=t0_z;t1_old_z<=t0_old_z;
    t1_covered<=t0_covered;t1_shadow<=t0_shadow;
    t1_red_product<=t0_texel[15:11]*t0_base[15:11];
    t1_green_product<=t0_texel[10:5]*t0_base[10:5];
    t1_blue_product<=t0_texel[4:0]*t0_base[4:0];
   end
   if(t1_valid)begin
    t2_idx<=t1_idx;t2_z<=t1_z;t2_old_z<=t1_old_z;
    t2_covered<=t1_covered;t2_color<=t1_color_shaded;
   end
   if(t2_valid)begin
    t3_pass<=t2_covered&&t2_z<t2_old_z;
    t3_idx<=t2_idx;
    t3_z<=t2_z;
    t3_color<=t2_color;
   end
   if(t3_valid&&t3_pass)begin
    colmem[t3_idx]<=t3_color;
    zmem[t3_idx]<=t3_z;
    fragments_passed<=fragments_passed+1'b1;
   end
   case(state)
    IDLE:if(begin_valid&&begin_ready)begin
     tx<=tile_x;ty<=tile_y;profile<=profile_standard;
     idx<=0;state<=CLEAR;
    end
    CLEAR:begin
     for(k=0;k<16;k=k+1)begin
      colmem[{k[3:0],idx[3:0]}]<=0;zmem[{k[3:0],idx[3:0]}]<=16'hffff;
     end
     if(idx==8'h0f)begin idx<=0;state<=READY;end
     else idx<=idx+1'b1;
    end
    READY:if(tri_valid&&tri_ready)begin
     active<=tri_data;active_ground<=tri_ground;issued<=0;completed<=0;
     state<=BBOX_MINMAX;
    end else if(finish_valid&&finish_ready)begin idx<=0;state<=EXPORT_BANK0;end
    BBOX_MINMAX:begin
     min_x_q<=min3(active[11:0],active[35:24],active[59:48]);
     max_x_q<=max3(active[11:0],active[35:24],active[59:48]);
     min_y_q<=min3(active[23:12],active[47:36],active[71:60]);
     max_y_q<=max3(active[23:12],active[47:36],active[71:60]);
     state<=BBOX_APPLY;
    end
    BBOX_APPLY:begin
     sample_x<=bb_xmin;sample_y<=bb_ymin;
     bbox_x0<=bb_xmin;bbox_x1<=bb_xmax;bbox_y1<=bb_ymax;
     state<=bbox_empty?READY:SETUP;
    end
    SETUP:if(cfg_ready)state<=DRAW;
    DRAW:if(pix_ready)begin
     issued<=issued+1'b1;
     if(sample_x==bbox_x1)begin
       sample_x<=bbox_x0;
       if(sample_y==bbox_y1)state<=DRAIN;
       else sample_y<=sample_y+1'b1;
     end else sample_x<=sample_x+1'b1;
    end
    DRAIN:if(drained_q)
     state<=READY;
    // The tile writes have fully drained before these captures. No bank
    // register changes while its 128 pixels are being exported.
    EXPORT_BANK0:begin
     for(bank_i=0;bank_i<128;bank_i=bank_i+1)
      neon_bank_q[bank_i]<=colmem[bank_i];
     state<=EXPORT_GROUP;
    end
    EXPORT_BANK1:begin
     for(bank_i=0;bank_i<128;bank_i=bank_i+1)
      neon_bank_q[bank_i]<=colmem[bank_i+128];
     state<=EXPORT_GROUP;
    end
    EXPORT_GROUP:begin
     for(bank_i=0;bank_i<8;bank_i=bank_i+1)begin
      export_group_q[bank_i]<=export_group_data[bank_i];
      export_group_z_q[bank_i]<=export_group_z_data[bank_i];
     end
     state<=EXPORT;
    end
    EXPORT_PREP:begin
     export_color_q<=export_group_q[idx[6:4]];
     export_z_q<=export_group_z_q[idx[6:4]];
     state<=EXPORT;
    end
    EXPORT:if(pixel_valid&&pixel_ready)begin
     if(idx==8'hff)begin idx<=0;state<=IDLE;tile_done<=1;end
     else if(idx==8'h7f)begin idx<=idx+1'b1;state<=EXPORT_BANK1;end
     else begin
      // Prepare the local 16:1 selections for idx+1 while the current
      // pixel is being accepted. Leave every output stable on a stall.
      for(bank_i=0;bank_i<8;bank_i=bank_i+1)begin
       export_group_q[bank_i]<=export_group_next[bank_i];
       export_group_z_q[bank_i]<=export_group_z_next[bank_i];
      end
      idx<=idx+1'b1;
      state<=EXPORT;
     end
    end
    default:state<=IDLE;
   endcase
  end
 end
endmodule
