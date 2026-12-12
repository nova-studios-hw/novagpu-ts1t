`timescale 1ns/1ps
// Stage8 real geometry-to-textured-framebuffer RTL research pipeline:
// MVP(FP32 shared NEON) -> homogeneous clipping -> perspective viewport
// -> scene triangle store -> automatic tile binning -> Z+perspective UV
// -> RGB565 texture modulate -> confirmed writes -> double-buffer swap
// -> stage4/6-compatible scanout.
// Host inputs: XYZ FP32 triangle, row-major MVP FP32, UV Q16.16.
// This path is separate from the historic stage7 pixel shader/RT path;
// the platform top exposes both paths through selected video and a shared
// external memory arbiter. No board DDR/HDMI/PCIe PHY is supplied.
module nova_v1_stage8_render_core #(
 parameter MAX_TRIANGLES=64,
 parameter LOCAL_TILE_SINK=0,
 parameter REGISTERED_SHADOW=0,
 parameter [31:0] FRAME1_BASE=32'h0012c000
)(
 output wire tile_write,output wire [9:0] tile_pixel_x,output wire [8:0] tile_pixel_y,
 output wire [15:0] tile_rgb565,
 output wire [10:0] shadow_x,output wire [9:0] shadow_y,
 input wire clk,rst_n,
 input wire mpe_enable,mpe_invalidate,
 input wire neon_enable,material_ground,cull_enable,shadow_enable,shadow_hit,
 input wire [4:0] neon_red_bias,neon_blue_bias,
 input wire [5:0] neon_green_bias,
 output wire [31:0] mpe_demands,mpe_issued,mpe_hits,mpe_wasted,mpe_errors,mpe_stalls,
 input wire frame_begin_valid,output wire frame_begin_ready,
 input wire profile_standard,
 input wire triangle_valid,output wire triangle_ready,
 input wire [511:0] mvp_matrix,input wire [287:0] xyz_fp32,
 input wire [191:0] uv_q16,input wire [15:0] triangle_color,
 input wire frame_end_valid,output wire frame_end_ready,
 output wire frame_done_valid,input wire frame_done_ready,
 output wire frame_done_ok,
 input wire tex_valid,output wire tex_ready,
 input wire [3:0] tex_u,tex_v,input wire [15:0] tex_rgb565,
 input wire scan_start_valid,output wire scan_start_ready,
 output wire scan_valid,input wire scan_ready,
 output wire [10:0] scan_x,output wire [9:0] scan_y,
 output wire [15:0] scan_rgb565,output wire scan_line_last,
 output wire scan_busy,output wire front_valid,
 output wire mem_req_valid,input wire mem_req_ready,
 output wire mem_req_write,output wire [31:0] mem_req_addr,mem_req_data,
 input wire mem_rsp_valid,output wire mem_rsp_ready,
 input wire [31:0] mem_rsp_data,input wire mem_rsp_error,
 output wire error,
 output reg [31:0] frames_rendered,triangles_received,
 output wire [15:0] triangles_stored,
 output wire [31:0] tiles_processed,triangles_binned,
 output wire [31:0] fragments_tested,fragments_passed,
 output wire [31:0] confirmed_writes,
 output reg [31:0] fp_operations
);
 localparam IDLE=0,COLLECT=1,RENDER=2,REPLY=3;
 localparam G_IDLE=0,G_MVP=1,G_CLIP=2;
 reg [1:0] state,geom_state;
 reg profile,front_sel,has_front,front_profile;
 reg [191:0] saved_uv;
 reg [15:0] saved_color;
 reg saved_ground,cull_q;
 wire tri_ground;
 reg geometry_error;
 wire [31:0] back_base=front_sel?32'd0:FRAME1_BASE;
 wire [31:0] front_base=front_sel?FRAME1_BASE:32'd0;
 wire bm_begin_ready,bm_end_ready,bm_store_ready,bm_done;
 wire bm_overflow;
 wire [5:0] tx,ty;
 wire tv,trv,ev;
 wire tr,tready,er;
 wire [423:0] tri_data;
 wire [15:0] fp_count;
 wire mvp_out_ready,clip_done_ready,proj_out_ready;
 wire mvp_ready,mvp_valid,mvp_error;
 wire [383:0] xyzw;
 wire clip_ready,clip_tv,clip_tr,clip_done,clip_error;
 wire [575:0] clip_in,clip_tri;
 wire proj_ready,proj_valid,proj_error,proj_degenerate;
 wire [423:0] proj_data;
 wire render_idle,writer_idle,writer_error;
 wire [9:0] px;
 wire [8:0] py;
 wire [15:0] pc,pz;
 wire pv,pr,pbound,plast;
 wire [31:0] r_waddr,r_wdata;
 wire r_wvalid,r_wready,r_wresp,r_wrsprdy,r_wrerr;
 wire r_svalid,r_sready,r_srsp,r_ssprdy,r_serror;
 wire [31:0] r_saddr,r_sdata;
 wire scan_raw_ready,scan_sticky,scan_done;
 wire [15:0] ignored_scan_z;
 wire [31:0] ignored_frame_id,ignored_scan_pixels,ignored_frames_presented,ignored_stalls;
 wire ignored_frame_last;
 wire fabric_err;
 wire [31:0] ignored_grants0,ignored_grants1,ignored_grants2,ignored_grants3;
 wire [3:0] polygon_count;
 assign front_valid=has_front;
 assign frame_begin_ready=rst_n&&state==IDLE&&bm_begin_ready;
 assign triangle_ready=rst_n&&state==COLLECT&&geom_state==G_IDLE&&mvp_ready;
 assign frame_end_ready=rst_n&&state==COLLECT&&geom_state==G_IDLE&&bm_end_ready;
 assign frame_done_valid=rst_n&&state==REPLY;
 assign frame_done_ok=!(geometry_error||bm_overflow||writer_error||fabric_err||scan_sticky);
 assign error=!frame_done_ok;
 // Explicit protocol sequencing, each original triangle is processed in order.
 nova_v1_fp32_mvp3 mvp(
  .clk(clk),.rst_n(rst_n),
  .in_valid(triangle_valid&&triangle_ready),.in_ready(mvp_ready),
  .mvp(mvp_matrix),.xyz(xyz_fp32),
  .out_valid(mvp_valid),.out_ready(mvp_out_ready),
  .xyzw(xyzw),.out_error(mvp_error),.fp_operations(fp_count));
 function [31:0] f32_to_q16;
  input [31:0] v;
  reg [7:0] e;
  reg [23:0] sig;
  reg [63:0] mag;
  begin
    e=v[30:23];sig={e!=0,v[22:0]};mag=0;
    if(e>=8'd111 && e<8'd142)begin
      if(e<=8'd134)mag=sig>>(134-e);
      else mag={40'd0,sig}<<(e-134);
    end
    f32_to_q16=v[31]?(-mag[31:0]):mag[31:0];
  end
 endfunction
 reg [575:0] fixed_in;
 reg fp_bad;
 integer i,j;
 always @*begin
  fixed_in=0;fp_bad=mvp_error;
  for(i=0;i<3;i=i+1)begin
   for(j=0;j<4;j=j+1)begin
     fixed_in[i*192+j*32+:32]=f32_to_q16(xyzw[i*128+j*32+:32]);
     if(xyzw[i*128+j*32+23+:8]>=8'd142)fp_bad=1;
   end
   fixed_in[i*192+128+:32]=saved_uv[i*64+:32];
   fixed_in[i*192+160+:32]=saved_uv[i*64+32+:32];
  end
 end
 assign clip_in=fixed_in;
 assign mvp_out_ready=(geom_state==G_MVP)&&(fp_bad||clip_ready);
 assign clip_done_ready=(geom_state==G_CLIP)&&!proj_valid&&proj_ready;
 assign proj_out_ready=proj_error||proj_degenerate||bm_store_ready;
 nova_v1_stage8_hclip clipper(
  .clk(clk),.rst_n(rst_n),
  .in_valid(geom_state==G_MVP&&mvp_valid&&!fp_bad),.in_ready(clip_ready),
  .in_vertices(clip_in),
  .tri_valid(clip_tv),.tri_ready(clip_tr),.tri_vertices(clip_tri),
  .tri_last(),.done_valid(clip_done),
  .done_ready(clip_done_ready),
  .clip_error(clip_error),.polygon_count(polygon_count));
 nova_v1_stage8_project projector(
  .clk(clk),.rst_n(rst_n),
  .tri_valid(clip_tv&&geom_state==G_CLIP),.tri_ready(proj_ready),
  .tri_vertices(clip_tri),.color_rgb565(saved_color),
  .profile_standard(profile),
  .out_valid(proj_valid),.out_ready(proj_out_ready),
  .out_triangle(proj_data),.out_degenerate(proj_degenerate),.out_error(proj_error));
 assign clip_tr=proj_ready&&geom_state==G_CLIP;
 nova_v1_stage8_binner #(.MAX_TRIANGLES(MAX_TRIANGLES)) binner(
  .clk(clk),.rst_n(rst_n),
  .begin_valid(frame_begin_valid&&frame_begin_ready),
  .begin_ready(bm_begin_ready),.profile_standard(profile_standard),
  .cull_enable(cull_q),.store_material_ground(saved_ground),
  .tri_ground(tri_ground),
  .store_valid(proj_valid&&!proj_error&&!proj_degenerate),.store_ready(bm_store_ready),
  .store_triangle(proj_data),
  .end_valid(frame_end_valid&&frame_end_ready),.end_ready(bm_end_ready),
  .tile_valid(tv),.tile_ready(tr),.tile_x(tx),.tile_y(ty),
  .tri_valid(trv),.tri_ready(tready),.tri_data(tri_data),
  .finish_valid(ev),.finish_ready(er),
  .done_valid(bm_done),.done_ready(state==RENDER&&render_idle&&writer_idle&&!scan_busy),
  .overflow(bm_overflow),.triangles_stored(triangles_stored),
  .tiles_processed(tiles_processed),.triangles_emitted(triangles_binned));
 nova_v1_stage8_uv_tile #(.REGISTERED_SHADOW(REGISTERED_SHADOW)) tile_renderer(
  .shadow_x(shadow_x),.shadow_y(shadow_y),
  .clk(clk),.rst_n(rst_n),.profile_standard(profile),
  .neon_enable(neon_enable),.neon_red_bias(neon_red_bias),
  .neon_green_bias(neon_green_bias),.neon_blue_bias(neon_blue_bias),
  .tri_ground(tri_ground),.shadow_enable(shadow_enable),
  .shadow_hit(shadow_hit),
  .begin_valid(tv),.begin_ready(tr),.tile_x(tx),.tile_y(ty),
  .tri_valid(trv),.tri_ready(tready),.tri_data(tri_data),
  .finish_valid(ev),.finish_ready(er),
  .tex_valid(tex_valid),.tex_ready(tex_ready),
  .tex_u(tex_u),.tex_v(tex_v),.tex_rgb565(tex_rgb565),
  .pixel_valid(pv),.pixel_ready(pr),.pixel_x(px),.pixel_y(py),
  .pixel_color(pc),.pixel_z(pz),.pixel_in_bounds(pbound),
  .pixel_last(plast),.idle(render_idle),.tile_done(),
  .fragments_tested(fragments_tested),.fragments_passed(fragments_passed));
 assign tile_write=LOCAL_TILE_SINK && pv && pr && pbound;
 assign tile_pixel_x=px;assign tile_pixel_y=py;assign tile_rgb565=pc;
 generate if(LOCAL_TILE_SINK)begin: local_sink
   reg [31:0] writes;
   always @(posedge clk)begin
     if(!rst_n)writes<=0;
     else if(tile_write)writes<=writes+1'b1;
   end
   assign confirmed_writes=writes;
   assign pr=rst_n;assign writer_idle=1'b1;assign writer_error=1'b0;
   assign r_wvalid=0;assign r_waddr=0;assign r_wdata=0;assign r_wrsprdy=1'b1;
 end else begin: external_sink
 nova_v1_stage8_fb_writer writer(
  .clk(clk),.rst_n(rst_n),.profile_standard(profile),.back_base(back_base),
  .pixel_valid(pv),.pixel_ready(pr),.pixel_x(px),.pixel_y(py),
  .pixel_color(pc),.pixel_z(pz),.pixel_in_bounds(pbound),
  .mem_req_valid(r_wvalid),.mem_req_ready(r_wready),
  .mem_req_addr(r_waddr),.mem_req_data(r_wdata),
  .mem_rsp_valid(r_wresp),.mem_rsp_ready(r_wrsprdy),
  .mem_rsp_error(r_wrerr),
  .idle(writer_idle),.error(writer_error),.writes_confirmed(confirmed_writes));
 end endgenerate
 assign scan_start_ready=has_front&&scan_raw_ready&&rst_n&&state!=REPLY;
 nova_v1_scanout_stream #(.ENABLE_LINECACHE(1)) scanner(
  .clk(clk),.rst_n(rst_n),
  .start_valid(scan_start_valid&&scan_start_ready),.start_ready(scan_raw_ready),
  .profile_standard(front_profile),.frame_id(frames_rendered),
  .front_base(front_base),
  .read_req_valid(r_svalid),.read_req_ready(r_sready),
  .read_req_addr(r_saddr),.read_rsp_valid(r_srsp),
  .read_rsp_ready(r_ssprdy),.read_rsp_data(r_sdata),.read_rsp_error(r_serror),
  .out_valid(scan_valid),.out_ready(scan_ready),
  .out_x(scan_x),.out_y(scan_y),.out_rgb565(scan_rgb565),.out_z16(ignored_scan_z),
  .out_frame_id(ignored_frame_id),.out_line_last(scan_line_last),
  .out_frame_last(ignored_frame_last),.busy(scan_busy),.frame_done_pulse(scan_done),
  .pixels_presented(ignored_scan_pixels),.frames_presented(ignored_frames_presented),
  .stall_cycles(ignored_stalls),.sticky_error(scan_sticky));
 // MPE is on the REAL scanout read path, never on speculative writes.
 // Prefetch is optional and invalidated after frame swap by the host.
 wire p_v,p_ready,p_rsp,p_rspready,p_err;
 wire [31:0] p_addr,p_data;
 nova_v1_mpe_prefetch #(.BASE(32'd0),.BYTES(32'd2457600)) mpe_scanner(
  .clk(clk),.rst_n(rst_n),.enable(mpe_enable),
  .invalidate(mpe_invalidate || (state==RENDER && bm_done)),
  .req_valid(r_svalid),.req_ready(r_sready),.req_addr(r_saddr),
  .rsp_valid(r_srsp),.rsp_ready(r_ssprdy),.rsp_data(r_sdata),.rsp_error(r_serror),
  .mem_req_valid(p_v),.mem_req_ready(p_ready),.mem_req_addr(p_addr),
  .mem_rsp_valid(p_rsp),.mem_rsp_ready(p_rspready),
  .mem_rsp_data(p_data),.mem_rsp_error(p_err),
  .demand_misses(mpe_demands),.prefetch_issued(mpe_issued),
  .prefetch_hits(mpe_hits),.prefetch_wasted(mpe_wasted),
  .prefetch_errors(mpe_errors),.demand_stalls(mpe_stalls)
 );
 nova_v1_mem_fabric3 fabric(
  .clk(clk),.rst_n(rst_n),
  .w_valid(r_wvalid),.w_ready(r_wready),.w_addr(r_waddr),.w_data(r_wdata),
  .w_rsp_valid(r_wresp),.w_rsp_ready(r_wrsprdy),.w_rsp_error(r_wrerr),
  .t_valid(1'b0),.t_ready(),.t_addr(32'd0),
  .t_rsp_valid(),.t_rsp_ready(1'b1),.t_rsp_data(),.t_rsp_error(),
  .v_valid(p_v),.v_ready(p_ready),.v_addr(p_addr),
  .v_rsp_valid(p_rsp),.v_rsp_ready(p_rspready),.v_rsp_data(p_data),.v_rsp_error(p_err),
  .mem_req_valid(mem_req_valid),.mem_req_ready(mem_req_ready),
  .mem_req_write(mem_req_write),.mem_req_addr(mem_req_addr),.mem_req_data(mem_req_data),
  .mem_rsp_valid(mem_rsp_valid),.mem_rsp_ready(mem_rsp_ready),
  .mem_rsp_data(mem_rsp_data),.mem_rsp_error(mem_rsp_error),
  .write_grants(ignored_grants0),.texture_grants(ignored_grants1),
  .video_grants(ignored_grants2),.completed(ignored_grants3),
  .protocol_error(fabric_err));
 always @(posedge clk)begin
  if(!rst_n)begin
   state<=IDLE;geom_state<=G_IDLE;profile<=0;front_sel<=0;
   has_front<=0;front_profile<=0;geometry_error<=0;
   saved_uv<=0;saved_color<=0;saved_ground<=0;cull_q<=0;frames_rendered<=0;triangles_received<=0;
   fp_operations<=0;
  end else begin
   case(state)
    IDLE:if(frame_begin_valid&&frame_begin_ready)begin
      state<=COLLECT;geom_state<=G_IDLE;profile<=profile_standard;
      cull_q<=cull_enable;
      geometry_error<=0;triangles_received<=0;fp_operations<=0;
    end
    COLLECT:begin
      case(geom_state)
       G_IDLE:if(triangle_valid&&triangle_ready)begin
         saved_uv<=uv_q16;saved_color<=triangle_color;
         saved_ground<=material_ground;
         triangles_received<=triangles_received+1'b1;
         geom_state<=G_MVP;
       end
       G_MVP:if(mvp_valid&&mvp_out_ready)begin
         fp_operations<=fp_operations+{16'd0,fp_count};
         if(fp_bad)begin geometry_error<=1;geom_state<=G_IDLE;end
         else geom_state<=G_CLIP;
       end
       G_CLIP:begin
         if(proj_valid&&proj_out_ready&&proj_error)geometry_error<=1;
         if(clip_done&&clip_done_ready)begin
           if(clip_error)geometry_error<=1;
           geom_state<=G_IDLE;
         end
       end
      endcase
      if(frame_end_valid&&frame_end_ready)state<=RENDER;
    end
    RENDER:if(bm_done&&render_idle&&writer_idle&&!scan_busy)begin
      if(!geometry_error&&!bm_overflow&&!writer_error&&!fabric_err&&!scan_sticky)begin
        front_sel<=!front_sel;front_profile<=profile;has_front<=1;
        frames_rendered<=frames_rendered+1'b1;
      end
      state<=REPLY;
    end
    REPLY:if(frame_done_ready)state<=IDLE;
    default:state<=IDLE;
   endcase
  end
 end
endmodule
