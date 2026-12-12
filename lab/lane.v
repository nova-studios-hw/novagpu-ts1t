`timescale 1ns/1ps
module lane(input wire clk,reset_n,input wire [2:0] enable_in,
 input wire vs_in,hs_in,de_in,input wire [7:0] r_in,g_in,b_in,
 output wire clk_o,output reg vs_out,hs_out,de_out,
 output reg [7:0] r_out,g_out,b_out,output wire [2:0] led);
 assign clk_o=clk;
 reg [1:0] reset_pipe;
 always @(posedge clk or negedge reset_n)
   if(!reset_n) reset_pipe<=0; else reset_pipe<={reset_pipe[0],1'b1};
 wire rst_n=reset_pipe[1];
 reg [10:0] x; reg [9:0] y;
 reg prev_vs,prev_de,front,have_image;
 wire edge_vs=vs_in&&!prev_vs;
 // Input coordinates are used ONLY by the host packet decoder. A long
 // inactive-DE interval reacquires vertical origin independently of VS polarity.
 // 4096 pixel clocks exceed a single horizontal blank and a missing line.
 reg [12:0] input_blank;
 wire input_frame_start=!de_in && ((input_blank==13'd4095) ||
                         (edge_vs && (y==10'd0 || y>=10'd720)));
 // The output is an autonomous 720p60 raster on the existing pixel clock.
 // Incoming HS/VS/DE are deliberately not used to position output pixels.
 reg [10:0] scan_x;
 reg [9:0] scan_y;
 wire scan_de=scan_x<11'd1280 && scan_y<10'd720;
 wire scan_hs=scan_x>=11'd1390 && scan_x<11'd1430;
 wire scan_vs=scan_y>=10'd725 && scan_y<10'd730;
 wire scan_line_end=scan_x==11'd1649;
 wire scan_frame_end=scan_line_end && scan_y==10'd749;
 wire present_boundary=scan_x==11'd0 && scan_y==10'd720;
 wire clear_ok,load_ok,ray_ok,ray_done,hit,rt_fault;
 localparam POSE=0,CLEAR=1,LOAD=2,RAY_COORD=3,RAY_SEND=4,RAY_WAIT=5,
   BEGIN_FRAME=6,TRIANGLE=7,END_FRAME=8,WAIT_FRAME=9,PRESENT=10,FAULT=11,TEXTURE=12,TOKEN_FACE=13,TOKEN_MATERIAL=14,TOKEN_WAIT=15;
 localparam HOST_MATRIX=25, SHADOW_FETCH=26, FACE_FETCH=27, SMOOTH=28, TEX_FETCH=29, TEX_SELECT=30, TEX_WRITE=31;
 localparam COORD_WAIT=16, FILTER=17, SKIP_RAY=18, SHADE=19, MID_START=20, MID_INPUT=21, MID_OUTPUT=22, PREP_SHADOW_TRI=23, PREP_SHADOW_BOUNDS=24;
 reg [4:0] state;
 reg [3:0] tri_num;
 reg [7:0] angle;
 reg [9:0] ray_num;
 reg [895:0] poses[0:255];
 initial $readmemh("pose.hex",poses);
 reg [895:0] pose;
 reg [287:0] vertices;
 reg [15:0] color;
 reg [11:0] indices;
 always @* begin
  vertices=0;color=0;
  case(tri_num)
`include "faces.vh"
  endcase
  indices=0;
  case(tri_num)
`include "indices.vh"
  endcase
 end
 // Row zero holds the projection. Each following row is one triangle.
 wire scene_active;
 wire [3:0] scene_count,scene_casters;
 wire [511:0] scene_record;
 reg [511:0] scene_matrix;
 reg [7:0] tex_index;
 reg [15:0] host_texel;
 wire tex_phase=(state==TEX_FETCH || state==TEX_SELECT || state==TEX_WRITE);
 wire [4:0] scene_row=tex_phase ? (5'd15+{2'b0,tex_index[7:5]}) : (state==POSE || state==CLEAR || state==HOST_MATRIX)
                       ? 5'd0 : {1'b0,tri_num}+5'd1;
 nova_scene_link host_link(.clk(clk),.rst_n(rst_n),.de(de_in),.bit_in(r_in[7]),
  .frame_start(input_frame_start),.x(x),.y(y),.boundary(state==POSE),.read_row(scene_row),
  .record(scene_record),.active(scene_active),.triangles(scene_count),.casters(scene_casters));
 wire [287:0] face_xyz=scene_active?scene_record[287:0]:vertices;
 wire [15:0] face_rgb=scene_active?scene_record[303:288]:color;
 reg face_receiver;
 reg [191:0] submitted_uv;
 wire [191:0] packed_uv;
 genvar component;
 generate for(component=0;component<6;component=component+1)begin: uv_expand
  assign packed_uv[component*32+:32]={16'd0,scene_record[464+component*8+:8],8'd0};
 end endgenerate
 // One tagged face waits for its RGB565 material before submission to MVP.
 wire token_ready,pair_valid;
 wire [287:0] paired_geometry,paired_material;
 wire [3:0] paired_face;
 reg [287:0] submitted_geometry;
 reg [15:0] submitted_color;
 token_matching_unit #(.NUM_SLOTS(8),.TAG_WIDTH(4),.DATA_WIDTH(288),.TIMEOUT(8)) matcher(
  .clk(clk),.rst_n(rst_n),.in_tag(tri_num),
  .in_data(state==TOKEN_FACE ? face_xyz : {272'd0,face_rgb}),
  .in_valid(state==TOKEN_FACE || state==TOKEN_MATERIAL),.in_ready(token_ready),
  .fire_tag(paired_face),.fire_valid(pair_valid),.fire_data_a(paired_geometry),
  .fire_data_b(paired_material),.occupancy());
 wire [383:0] world=pose[895:512];
 // The reference STA identified a 23.222 ns ROM/vertex/minmax/BVH path.
 // Decompose it into explicit SINGLE-CLOCK registered steps:
 // pose ROM -> world_shadow_q -> {vertices, tag} -> minmax_q -> BVH.
 // No TTU/BVH load occurs until all vertex and tag data are aligned.
 // The full pose remains unchanged for MVP, tokens, GIA and rendering.
 reg [383:0] world_shadow_q;
 reg [143:0] ray_tri_q;
 reg [3:0] shadow_tag_q;
 reg signed [16:0] shadow_lo_q,shadow_hi_q;
 wire [143:0] next_shadow_tri={
  world_shadow_q[indices[11:8]*48+:48],
  world_shadow_q[indices[7:4]*48+:48],
  world_shadow_q[indices[3:0]*48+:48]};
 wire [143:0] ray_tri=ray_tri_q;
 function signed [16:0] shadow_project(input [47:0] v);
  shadow_project=$signed(v[15:0])+$signed(v[47:32]);
 endfunction
 wire signed [16:0] p0=shadow_project(ray_tri_q[47:0]);
 wire signed [16:0] p1=shadow_project(ray_tri_q[95:48]);
 wire signed [16:0] p2=shadow_project(ray_tri_q[143:96]);
 wire signed [16:0] p_min_01=p0<p1?p0:p1;
 wire signed [16:0] p_max_01=p0>p1?p0:p1;
 wire signed [16:0] shadow_lo=p_min_01<p2?p_min_01:p2;
 wire signed [16:0] shadow_hi=p_max_01>p2?p_max_01:p2;
 // Predict the first cube vertex to schedule the shadow half nearest its motion first.
 wire prediction_ready,prediction_out,prediction_trusted;
 wire signed [17:0] predicted_x;
 reg right_first;
 reg [15:0] observation_frame;
 gia_predictor #(.INDEX_BITS(1)) geometry_prediction(
  .clk(clk),.rst_n(rst_n),.obs_valid(state==LOAD && tri_num==0 && load_ok),.obs_ready(prediction_ready),
  .object_id(8'd0),.frame_id(observation_frame),.x(world_shadow_q[15:0]),.y(world_shadow_q[31:16]),
  .z(world_shadow_q[47:32]),.out_valid(prediction_out),.out_ready(1'b1),
  .trusted(prediction_trusted),.px(predicted_x));
 always @(posedge clk)begin
  if(!rst_n)begin right_first<=0;observation_frame<=0;end
  else begin
   if(state==LOAD && tri_num==0 && load_ok && prediction_ready)observation_frame<=observation_frame+1'b1;
   if(prediction_out)right_first<=prediction_trusted && !predicted_x[17];
  end
 end
 wire [9:0] scheduled_ray=ray_num ^ (right_first ? 10'd32 : 10'd0);
 reg signed [15:0] ox,oz;
 // One lookup per pose. Move the parallel shadow sampling grid coherently.
 wire signed [15:0] wave_x;
 wire wave_valid;
 reg signed [15:0] shadow_offset;
 // HOST_MATRIX follows POSE (the scene bank commits at POSE). AFA remains
 // animated for ROM. External packets have no time field: use phase zero
 // and a fixed sample, so repeated packets never animate the shadow.
 afa wave(.clk(clk),.rst_n(rst_n),.enable(state==HOST_MATRIX),.phase_reset(scene_active),
  .lut_x(scene_active ? 8'd0 : angle),.lut_y(8'd0),.lut_valid(state==HOST_MATRIX),.delta_x(wave_x),.out_valid(wave_valid));
 always @(posedge clk)begin
  if(!rst_n) shadow_offset<=0;
  else if(wave_valid) shadow_offset<=wave_x >>> 7;
 end
 wire admit_ray;
 budget_controller #(.WINDOW(128),.RT_PERCENT(90)) ray_budget(
  .clk(clk),.rst_n(rst_n),.frame_start(state==CLEAR),.rt_active(state==RAY_WAIT),
  .budget_ok(admit_ray));
 wire coord_ready,coord_valid,coord_error;
 wire [31:0] coord_word,cache_addr,cache_data,rom_addr;
 wire cache_req,cache_ready,cache_valid,cache_take,cache_error,rom_req,rom_take;
 reg rom_valid;
 reg [31:0] rom_word;
 nova_v1_mpe_prefetch #(.BASE(0),.BYTES(4096)) coordinates(
  .clk(clk),.rst_n(rst_n),.enable(1'b1),.invalidate(1'b0),
  .req_valid(state==RAY_COORD),.req_ready(coord_ready),.req_addr({20'd0,scheduled_ray,2'b00}),
  .rsp_valid(coord_valid),.rsp_ready(state==COORD_WAIT),.rsp_data(coord_word),.rsp_error(coord_error),
  .mem_req_valid(cache_req),.mem_req_ready(cache_ready),.mem_req_addr(cache_addr),
  .mem_rsp_valid(cache_valid),.mem_rsp_ready(cache_take),.mem_rsp_data(cache_data),.mem_rsp_error(cache_error));
 nexus_cache #(.INDEX_BITS(4)) coord_cache(.clk(clk),.rst_n(rst_n),
  .req_valid(cache_req),.req_ready(cache_ready),.req_addr(cache_addr),
  .rsp_valid(cache_valid),.rsp_ready(cache_take),.rsp_data(cache_data),.rsp_error(cache_error),
  .mem_req_valid(rom_req),.mem_req_ready(!rom_valid),.mem_req_addr(rom_addr),
  .mem_rsp_valid(rom_valid),.mem_rsp_ready(rom_take),.mem_rsp_data(rom_word),.mem_rsp_error(1'b0));
 reg [31:0] coordinates_rom[0:1023];
 initial $readmemh("coordinates.hex",coordinates_rom);
 always @(posedge clk)begin
  if(!rst_n)rom_valid<=0;
  else if(rom_req && !rom_valid)begin rom_word<=coordinates_rom[rom_addr[11:2]];rom_valid<=1;end
  else if(rom_take)rom_valid<=0;
 end
 
 nova_shadow_visibility rt(.clk(clk),.rst_n(rst_n),
 .clear_valid(state==CLEAR),.clear_ready(clear_ok),.load_valid(state==LOAD),.load_ready(load_ok),
 .load_index(shadow_tag_q),.load_vertices(ray_tri),.ray_valid(state==RAY_SEND && admit_ray),.ray_ready(ray_ok),
 .origin_x(ox+shadow_offset),.origin_y(-16'sd77),.origin_z(oz),.dir_x(16'sd1),.dir_y(16'sd3),
 .dir_z(-16'sd1),.max_t(16'd128),.result_valid(ray_done),.result_ready(1'b1),
 .result_hit(hit),.result_error(rt_fault));
 reg [1023:0] mask;
 wire [10:0] sx;wire [9:0] sy;
 wire candidate;
 cube_shadow_bvh #(.PRECOMPUTED_BOUNDS(1)) bounds(.clk(clk),.clear(state==CLEAR),.load(state==LOAD && load_ok),
  .triangle(shadow_tag_q),.vertices(ray_tri),.pre_lo(shadow_lo_q),.pre_hi(shadow_hi_q),.ox(ox+shadow_offset),.oz(oz),.candidate(candidate));
 reg [2:0] exposure;
 always @(posedge clk)if(state==TOKEN_FACE && tri_num==0 && token_ready)
   exposure<=scene_active?scene_record[451:449]:3'b000;
 wire [127:0] shaded;
 wire shader_valid;
 shader_cluster material_shader(.clk(clk),.rst_n(rst_n),.in_valid(state==TOKEN_WAIT && pair_valid),
  .mvp_load(1'b0),
  .mvp_m00(32'd0), .mvp_m01(32'd0), .mvp_m02(32'd0), .mvp_m03(32'd0), .mvp_m10(32'd0), .mvp_m11(32'd0), .mvp_m12(32'd0), .mvp_m13(32'd0), .mvp_m20(32'd0), .mvp_m21(32'd0), .mvp_m22(32'd0), .mvp_m23(32'd0), .mvp_m30(32'd0), .mvp_m31(32'd0), .mvp_m32(32'd0), .mvp_m33(32'd0),
  .data_in({27'd0,paired_material[15:11],26'd0,paired_material[10:5],56'd0,8'hc0}),
  .data_in_b({27'd0,paired_material[15:11],26'd0,paired_material[10:5],64'd0}),
  .data_out(shaded),.out_valid(shader_valid));
 // Interpolate consecutive shadow masks in two 8x8 tiles. Geometry uses current pose.
 reg [1023:0] previous_mask;
 reg [6:0] mid_count;
 reg [3:0] mid_half;
 wire [9:0] mid_index={mid_half[3],mid_count[5:3],mid_half[2:0],mid_count[2:0]};
 reg host_last;
 always @(posedge clk)if(state==HOST_MATRIX)host_last<=scene_active;
 wire mid_bit=mid_count[6] || !have_image || scene_active || host_last ? mask[mid_index] : previous_mask[mid_index];
 wire mid_ready,mid_pixel_ready,mid_valid,mid_done;
 wire [5:0] mid_address;
 wire [15:0] mid_color;
 wire [9:0] coverage_wr_addr={mid_half[3],mid_address[5:3],mid_half[2:0],mid_address[2:0]};
 wire smooth_done,shadow;
 wire [3:0] mid_alpha={mid_color[15:12]};
 nova_shadow_filter filter480(.clk(clk),.rst_n(rst_n),.run(state==SMOOTH),
  .done(smooth_done),.wr(mid_valid),.wr_addr(coverage_wr_addr),.alpha(mid_alpha),
  .x(sx),.y(sy),.hit(shadow));
 mvu_interpolate #(.B(3),.PIPELINE(1)) shadow_midpoint(.clk(clk),.rst_n(rst_n),
  .start(state==MID_START),.start_ready(mid_ready),.pixel_valid(state==MID_INPUT),
  .pixel_ready(mid_pixel_ready),.pixel_color({16{mid_bit}}),.pixel_depth(16'd0),
  .pixel_object(8'd1),.motion_x(8'sd0),.motion_y(8'sd0),.out_valid(mid_valid),
  .out_ready(1'b1),.out_index(mid_address),.out_color(mid_color),.done(mid_done));
 wire begin_ok,tri_ok,end_ok,done,frame_ok,core_error,tex_ready;
 wire request,write_req,response_ready;wire [31:0] addr,wdata,frame_count;
 reg response;
 wire tile_write;wire [9:0] tile_x;wire [8:0] tile_y;wire [15:0] tile_rgb;
 nova_v1_stage8_render_core #(.MAX_TRIANGLES(24),.LOCAL_TILE_SINK(1),.REGISTERED_SHADOW(1)) core(.clk(clk),.rst_n(rst_n),
 .tile_write(tile_write),.tile_pixel_x(tile_x),.tile_pixel_y(tile_y),.tile_rgb565(tile_rgb),
 .profile_standard(1'b1),.mpe_enable(1'b1),.mpe_invalidate(1'b0),
 .neon_enable(1'b1),.neon_red_bias({4'd0,exposure[2]}),.neon_green_bias({5'd0,exposure[1]}),.neon_blue_bias({4'd0,exposure[0]}),
 .material_ground(face_receiver),.cull_enable(1'b0),.shadow_enable(1'b1),.shadow_hit(shadow),
 .shadow_x(sx),.shadow_y(sy),.frame_begin_valid(state==BEGIN_FRAME),.frame_begin_ready(begin_ok),
 .triangle_valid(state==TRIANGLE),.triangle_ready(tri_ok),.mvp_matrix(scene_matrix),
 .xyz_fp32(submitted_geometry),.uv_q16(submitted_uv),.triangle_color(submitted_color),.frame_end_valid(state==END_FRAME),
 .frame_end_ready(end_ok),.frame_done_valid(done),.frame_done_ok(frame_ok),.frame_done_ready(1'b1),
 .tex_valid(state==TEXTURE || state==TEX_WRITE),.tex_ready(tex_ready),.tex_u(tex_phase?tex_index[3:0]:4'd0),.tex_v(tex_phase?tex_index[7:4]:4'd0),.tex_rgb565(tex_phase?host_texel:16'hffff),
 .scan_start_valid(1'b0),.scan_ready(1'b0),.mem_req_valid(request),.mem_req_ready(!response),
 .mem_req_write(write_req),.mem_req_addr(addr),.mem_req_data(wdata),
 .mem_rsp_valid(response),.mem_rsp_ready(response_ready),.mem_rsp_data(32'd0),.mem_rsp_error(1'b0),
 .frames_rendered(frame_count),.error(core_error));
 // Address is contiguous over the two logical surfaces. Z was resolved inside each tile.
 reg [3:0] pixels[0:614399];
 // Three registered address/data stages. The last write drains before VS swap.
 reg we0,we1,we2;reg bank0,bank1;
 reg [18:0] row0,offset1;reg [9:0] col0;
 reg [19:0] address2;reg [3:0] color1,color2;
 reg [15:0] rgb0;
 // NEON processes all 128 lanes, including cleared background pixels.
 // The RGB value of a cleared pixel after saturation is exactly the bias.
 // Capture the comparison beside the corresponding color before PVA.
 reg colored0;
 wire [15:0] clear_rgb={4'd0,exposure[2],5'd0,exposure[1],4'd0,exposure[0]};
 wire [15:0] corrected_rgb;
 pva_color_v05 postprocess(.enable(1'b1),.color(rgb0),.result(corrected_rgb));
 always @(posedge clk)begin
   we0<=rst_n&&tile_write;we1<=rst_n&&we0;we2<=rst_n&&we1;
   row0<=tile_y*19'd640;col0<=tile_x;bank0<=!front;
   rgb0<=tile_rgb;colored0<=tile_rgb!=clear_rgb;
   offset1<=row0+col0;bank1<=bank0;color1<=colored0 && {corrected_rgb[15:14],corrected_rgb[10],corrected_rgb[4]}==0 ? 4'd1 : {corrected_rgb[15:14],corrected_rgb[10],corrected_rgb[4]};
   address2<=offset1+(bank1?20'd307200:20'd0);color2<=color1;
   if(we2)pixels[address2]<=color2;
 end
 always @(posedge clk) if(!rst_n)response<=0;
 else if(response&&response_ready)response<=0;
 else if(request&&!response)response<=1;
 
 
 
 // Source X sequence 0,0,1,2,2,3 ... from two source pixels per three beats.
 reg [9:0] col;reg [1:0] hphase,vphase;reg [18:0] row_base;
 wire inside_image=scan_de && scan_x>=11'd160 && scan_x<11'd1120;
 wire [19:0] display_addr=(front?20'd307200:20'd0)+row_base+col;
 reg [3:0] pixel;
 always @(posedge clk)pixel<=pixels[display_addr];
 // Stage the BRAM output before palette and HUD selection.
 reg [3:0] display_pixel_q;
 reg image_d,de_d,vs_d,hs_d,hud_d;
 reg [7:0] hud_color_d;
 reg image_q,de_q,vs_q,hs_q;
 reg [31:0] presented,repeated,ticks,render_cycles,last_render_cycles;
 reg [6:0] window_count,new_in_window,measured;
 reg measured_valid;
 wire swap=present_boundary && state==PRESENT && !we0 && !we1 && !we2 && !tile_write;
 function [14:0] glyph(input [3:0] code); begin case(code)
  0:glyph=15'b111101101101111;
  1:glyph=15'b010110010010111;
  2:glyph=15'b111001111100111;
  3:glyph=15'b111001111001111;
  4:glyph=15'b101101111001001;
  5:glyph=15'b111100111001111;
  6:glyph=15'b111100111101111;
  7:glyph=15'b111001001001001;
  8:glyph=15'b111101111101111;
  9:glyph=15'b111101111001111;
  10:glyph=15'b111100110100100;
  11:glyph=15'b110101110100100;
  12:glyph=15'b111100111001111;
  default:glyph=0;endcase end endfunction
 reg [7:0] decimal_fps; always @(posedge clk)begin case(measured)
  0:decimal_fps<=8'h00;
  1:decimal_fps<=8'h01;
  2:decimal_fps<=8'h02;
  3:decimal_fps<=8'h03;
  4:decimal_fps<=8'h04;
  5:decimal_fps<=8'h05;
  6:decimal_fps<=8'h06;
  7:decimal_fps<=8'h07;
  8:decimal_fps<=8'h08;
  9:decimal_fps<=8'h09;
  10:decimal_fps<=8'h10;
  11:decimal_fps<=8'h11;
  12:decimal_fps<=8'h12;
  13:decimal_fps<=8'h13;
  14:decimal_fps<=8'h14;
  15:decimal_fps<=8'h15;
  16:decimal_fps<=8'h16;
  17:decimal_fps<=8'h17;
  18:decimal_fps<=8'h18;
  19:decimal_fps<=8'h19;
  20:decimal_fps<=8'h20;
  21:decimal_fps<=8'h21;
  22:decimal_fps<=8'h22;
  23:decimal_fps<=8'h23;
  24:decimal_fps<=8'h24;
  25:decimal_fps<=8'h25;
  26:decimal_fps<=8'h26;
  27:decimal_fps<=8'h27;
  28:decimal_fps<=8'h28;
  29:decimal_fps<=8'h29;
  30:decimal_fps<=8'h30;
  31:decimal_fps<=8'h31;
  32:decimal_fps<=8'h32;
  33:decimal_fps<=8'h33;
  34:decimal_fps<=8'h34;
  35:decimal_fps<=8'h35;
  36:decimal_fps<=8'h36;
  37:decimal_fps<=8'h37;
  38:decimal_fps<=8'h38;
  39:decimal_fps<=8'h39;
  40:decimal_fps<=8'h40;
  41:decimal_fps<=8'h41;
  42:decimal_fps<=8'h42;
  43:decimal_fps<=8'h43;
  44:decimal_fps<=8'h44;
  45:decimal_fps<=8'h45;
  46:decimal_fps<=8'h46;
  47:decimal_fps<=8'h47;
  48:decimal_fps<=8'h48;
  49:decimal_fps<=8'h49;
  50:decimal_fps<=8'h50;
  51:decimal_fps<=8'h51;
  52:decimal_fps<=8'h52;
  53:decimal_fps<=8'h53;
  54:decimal_fps<=8'h54;
  55:decimal_fps<=8'h55;
  56:decimal_fps<=8'h56;
  57:decimal_fps<=8'h57;
  58:decimal_fps<=8'h58;
  59:decimal_fps<=8'h59;
  60:decimal_fps<=8'h60;
  default:decimal_fps<=0;endcase end
 wire [3:0] glyph_id=scan_x[6:4]==1?4'd10:scan_x[6:4]==2?4'd11:scan_x[6:4]==3?4'd12:scan_x[6:4]==4?decimal_fps[7:4]:decimal_fps[3:0];
 wire [14:0] glyph_bits=glyph(glyph_id);
 wire [2:0] glyph_row=scan_y[4:2]-3'd4;
 wire glyph_pixel=scan_x[3:2]<3 && glyph_bits[14-glyph_row*3-scan_x[3:2]];
 reg hud_q;reg [7:0] hud_color;
 // Optional board diagnostic (SW0). Synchronize the slow switch and latch
 // at vertical blank: no change of mode inside an active frame. The normal
 // mode (all switches OFF) is the GPU. Test colors do not read framebuffer.
 reg [1:0] diag_sync;
 reg diag_mode,diag_q,diag_d;
 reg [2:0] diag_rgb_q,diag_rgb_d;
 wire [2:0] diag_rgb={scan_x[8]^scan_y[8],scan_x[7],scan_y[7]};
 // Ingress: no lock or exact-period gate anywhere in the renderer/scanout.
 always @(posedge clk)begin
  if(!rst_n)begin prev_vs<=0;prev_de<=0;x<=0;y<=0;input_blank<=0;end
  else begin
   prev_vs<=vs_in;prev_de<=de_in;
   if(de_in)begin
    input_blank<=0;
    if(x<11'd1280)x<=x+1'b1;
   end else begin
    x<=0;
    if(input_blank<13'd4096)input_blank<=input_blank+1'b1;
   end
   if(input_frame_start)y<=0;
   else if(prev_de && !de_in && y<10'd720)y<=y+1'b1;
  end
 end
 // One fixed output raster: 1280/110/40/220, 720/5/5/20, positive HS/VS.
 // Start in blank, never at a fractional line. RGB and sync share the
 // existing M9K read -> registered palette/HUD -> output pipeline.
 always @(posedge clk)begin
  if(!rst_n)begin
   scan_x<=0;scan_y<=10'd720;col<=0;hphase<=0;vphase<=0;row_base<=0;
   diag_sync<=0;diag_mode<=0;diag_q<=0;diag_d<=0;diag_rgb_q<=0;diag_rgb_d<=0;
   display_pixel_q<=0;image_d<=0;de_d<=0;vs_d<=0;hs_d<=0;hud_d<=0;hud_color_d<=0;
   de_q<=0;vs_q<=0;hs_q<=0;image_q<=0;hud_q<=0;hud_color<=0;
   de_out<=0;hs_out<=0;vs_out<=0;r_out<=0;g_out<=0;b_out<=0;
  end else begin
   diag_sync<={diag_sync[0],enable_in[0]};
   if(present_boundary)diag_mode<=diag_sync[1];
   if(scan_line_end)begin
    scan_x<=0;
    if(scan_y==10'd749)scan_y<=0;
    else scan_y<=scan_y+1'b1;
   end else scan_x<=scan_x+1'b1;
   if(scan_frame_end)begin row_base<=0;vphase<=0;end
   else if(scan_line_end && scan_y<10'd719)begin
    if(vphase!=2'd0)row_base<=row_base+19'd640;
    vphase<=(vphase==2'd2) ? 2'd0 : (vphase+2'd1);
   end
   if(!inside_image)begin col<=0;hphase<=0;end
   else begin
    if(hphase!=2'd0 && col<10'd639)col<=col+1'b1;
    hphase<=(hphase==2'd2) ? 2'd0 : (hphase+2'd1);
   end
   image_q<=inside_image && have_image;
   de_q<=scan_de;vs_q<=scan_vs;hs_q<=scan_hs;
   hud_q<=scan_de && scan_y>=10'd16 && scan_y<10'd36 && scan_x>=11'd16 && scan_x<11'd92 && measured_valid;
   hud_color<=glyph_pixel ? 8'hff : 8'h18;
   diag_q<=scan_de && diag_mode;diag_rgb_q<=diag_rgb;
   display_pixel_q<=pixel;image_d<=image_q;de_d<=de_q;vs_d<=vs_q;hs_d<=hs_q;
   hud_d<=hud_q;hud_color_d<=hud_color;
   diag_d<=diag_q;diag_rgb_d<=diag_rgb_q;
   r_out<=diag_d ? {8{diag_rgb_d[2]}} : (hud_d ? hud_color_d : (image_d ? (display_pixel_q==4'd1 ? 8'd46 : {4{display_pixel_q[3:2]}}) : 8'd0));
   g_out<=diag_d ? {8{diag_rgb_d[1]}} : (hud_d ? hud_color_d : (image_d ? (display_pixel_q==4'd1 ? 8'd85 : {8{display_pixel_q[1]}}) : 8'd0));
   b_out<=diag_d ? {8{diag_rgb_d[0]}} : (hud_d ? hud_color_d : (image_d ? (display_pixel_q==4'd1 ? 8'd95 : {8{display_pixel_q[0]}}) : 8'd0));
   de_out<=de_d;hs_out<=hs_d;vs_out<=vs_d;
  end
 end
 assign led={state==FAULT,measured_valid&&measured==60,have_image};
 always @(posedge clk)begin
  if(!rst_n)begin state<=TEXTURE;angle<=0;tri_num<=0;ray_num<=0;front<=0;have_image<=0;
   presented<=0;repeated<=0;ticks<=0;window_count<=0;new_in_window<=0;measured<=0;
   measured_valid<=0;render_cycles<=0;last_render_cycles<=0;end
  else begin
   if(state!=PRESENT)render_cycles<=render_cycles+1'b1;
   if(present_boundary)begin ticks<=ticks+1'b1;if(!swap&&have_image)repeated<=repeated+1'b1;
    if(window_count==59)begin measured<=new_in_window+swap;window_count<=0;
     new_in_window<=0;measured_valid<=1;end
    else begin window_count<=window_count+1'b1;new_in_window<=new_in_window+swap;end
   end
   case(state)
    TEXTURE:if(tex_ready)state<=POSE;
    POSE:begin pose<=poses[angle];tri_num<=0;state<=CLEAR;end
    CLEAR:if(clear_ok)begin
     // Pose was clocked at POSE; capture world coordinates first.
     world_shadow_q<=pose[895:512];
     state<=HOST_MATRIX;
    end
    HOST_MATRIX:begin
     scene_matrix<=scene_active?scene_record:pose[511:0];
     if(scene_active)begin tex_index<=0;state<=TEX_FETCH;end
     else state<=SHADOW_FETCH;
    end
    TEX_FETCH:state<=TEX_SELECT;
    TEX_SELECT:begin host_texel<=scene_record[tex_index[4:0]*16+:16];state<=TEX_WRITE;end
    TEX_WRITE:if(tex_ready)begin
     if(tex_index!=255)begin tex_index<=tex_index+1'b1;state<=TEX_FETCH;end
     else if(scene_casters==0)begin mask<=0;mid_half<=0;state<=MID_START;end
     else state<=SHADOW_FETCH;
    end
    SHADOW_FETCH:state<=PREP_SHADOW_TRI;
    PREP_SHADOW_TRI:begin
     // Capture all three vertices AND their tag atomically.
     ray_tri_q<=scene_active?scene_record[447:304]:next_shadow_tri;
     if(scene_active && tri_num==0)world_shadow_q[47:0]<=scene_record[351:304];
     shadow_tag_q<=tri_num;
     state<=PREP_SHADOW_BOUNDS;
    end
    PREP_SHADOW_BOUNDS:begin
     // Precompute 17-bit signed extrema outside the update feedback path.
     shadow_lo_q<=shadow_lo;
     shadow_hi_q<=shadow_hi;
     state<=LOAD;
    end
    LOAD:if(load_ok)begin
     if(tri_num==(scene_active?scene_casters-4'd1:4'd11))begin ray_num<=0;state<=RAY_COORD;end
     else begin tri_num<=tri_num+1'b1;state<=SHADOW_FETCH;end
    end
    RAY_COORD:if(coord_ready)state<=COORD_WAIT;
    COORD_WAIT:if(coord_valid)begin {ox,oz}<=coord_word;state<=coord_error?FAULT:FILTER;end
    FILTER:state<=candidate?RAY_SEND:SKIP_RAY;
    RAY_SEND:if(ray_ok && admit_ray)state<=RAY_WAIT;
    RAY_WAIT,SKIP_RAY:if(ray_done || state==SKIP_RAY)begin mask[scheduled_ray]<=state==RAY_WAIT && hit;
     if(state==RAY_WAIT && rt_fault)state<=FAULT;else if(ray_num==1023)begin mid_half<=0;state<=MID_START;end
     else begin ray_num<=ray_num+1'b1;state<=RAY_COORD;end end
    MID_START:if(mid_ready)begin mid_count<=0;state<=MID_INPUT;end
    MID_INPUT:if(mid_pixel_ready)begin mid_count<=mid_count+1'b1;if(mid_count==127)state<=MID_OUTPUT;end
    MID_OUTPUT:if(mid_done)begin if(mid_half==15)begin previous_mask<=mask;state<=SMOOTH;end
     else begin mid_half<=mid_half+1'b1;state<=MID_START;end end
    SMOOTH:if(smooth_done)state<=BEGIN_FRAME;
    BEGIN_FRAME:if(begin_ok)begin tri_num<=0;state<=FACE_FETCH;end
    FACE_FETCH:state<=TOKEN_FACE;
    TOKEN_FACE:if(token_ready)begin
     submitted_uv<=scene_active?packed_uv:192'd0;
     face_receiver<=scene_active?scene_record[448]:(tri_num>=12);state<=TOKEN_MATERIAL;
    end
    TOKEN_MATERIAL:if(token_ready)state<=TOKEN_WAIT;
    TOKEN_WAIT:if(pair_valid)begin
     submitted_geometry<=paired_geometry;submitted_color<=paired_material[15:0];
     state<=paired_face==tri_num ? SHADE : FAULT;
    end
    SHADE:if(shader_valid)begin submitted_color<={shaded[100:96],shaded[69:64],submitted_color[4:0]};state<=TRIANGLE;end
    TRIANGLE:if(tri_ok)begin if(tri_num==(scene_active?scene_count-4'd1:4'd13))state<=END_FRAME;else begin tri_num<=tri_num+1'b1;state<=FACE_FETCH;end end
    END_FRAME:if(end_ok)state<=WAIT_FRAME;
    WAIT_FRAME:if(done)begin last_render_cycles<=render_cycles;state<=frame_ok?PRESENT:FAULT;end
    PRESENT:if(swap)begin front<=!front;have_image<=1;presented<=presented+1'b1;
     angle<=angle+1'b1;render_cycles<=0;state<=POSE;end
    default:state<=FAULT;
   endcase
  end
 end
endmodule






