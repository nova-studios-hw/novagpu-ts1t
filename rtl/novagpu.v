`timescale 1ns/1ps
// NovaGPU TS1T v1.0 Standard: a SINGLE 640x480 3D render pipeline.
// 1280x720 is an elastic *logical* scaled output, not a physical HDMI PHY.
// The PCIe port is AXI4-Lite at the output of a separately supplied endpoint.
// DDR memory controller, board clocks, video PHY and I/O constraints are external.
module novagpu #(parameter OUTPUT_720P=1) (
 input wire clk,rst_n,pix_clk,pix_rst_n,
 input wire [11:0] s_axi_awaddr,input wire s_axi_awvalid,
 output wire s_axi_awready,
 input wire [31:0] s_axi_wdata,input wire [3:0] s_axi_wstrb,
 input wire s_axi_wvalid,output wire s_axi_wready,
 output wire [1:0] s_axi_bresp,output wire s_axi_bvalid,
 input wire s_axi_bready,
 input wire [11:0] s_axi_araddr,input wire s_axi_arvalid,
 output wire s_axi_arready,
 output wire [31:0] s_axi_rdata,output wire [1:0] s_axi_rresp,
 output wire s_axi_rvalid,input wire s_axi_rready,
 output wire irq,
 output wire [7:0] vga_r,vga_g,vga_b,
 output wire vga_hs,vga_vs,vga_de,
 output wire hdmi_axis_tvalid,input wire hdmi_axis_tready,
 output wire [23:0] hdmi_axis_tdata,
 output wire hdmi_axis_tuser,hdmi_axis_tlast,
 output wire dp_axis_tvalid,input wire dp_axis_tready,
 output wire [23:0] dp_axis_tdata,
 output wire dp_axis_tuser,dp_axis_tlast,
 output wire mem_req_valid,input wire mem_req_ready,
 output wire mem_req_write,output wire [31:0] mem_req_addr,mem_req_data,
 input wire mem_rsp_valid,output wire mem_rsp_ready,
 input wire [31:0] mem_rsp_data,input wire mem_rsp_error,
 output wire pipeline_error,
 output wire [31:0] frames_rendered,vga_underflows
);
 wire mm_valid,mm_ready,mm_write,mm_rsp_valid,mm_rsp_ready,mm_rsp_error;
 wire [11:0] mm_addr;
 wire [31:0] mm_wdata,mm_rsp_data;
 wire [3:0] mm_wstrb;
 nova_v1_axilite_to_mmio axilite (
  .clk(clk),.rst_n(rst_n),
  .s_awaddr(s_axi_awaddr),.s_awvalid(s_axi_awvalid),.s_awready(s_axi_awready),
  .s_wdata(s_axi_wdata),.s_wstrb(s_axi_wstrb),
  .s_wvalid(s_axi_wvalid),.s_wready(s_axi_wready),
  .s_bresp(s_axi_bresp),.s_bvalid(s_axi_bvalid),.s_bready(s_axi_bready),
  .s_araddr(s_axi_araddr),.s_arvalid(s_axi_arvalid),.s_arready(s_axi_arready),
  .s_rdata(s_axi_rdata),.s_rresp(s_axi_rresp),
  .s_rvalid(s_axi_rvalid),.s_rready(s_axi_rready),
  .mm_valid(mm_valid),.mm_ready(mm_ready),.mm_write(mm_write),
  .mm_addr(mm_addr),.mm_wdata(mm_wdata),.mm_wstrb(mm_wstrb),
  .mm_rsp_valid(mm_rsp_valid),.mm_rsp_ready(mm_rsp_ready),
  .mm_rsp_data(mm_rsp_data),.mm_rsp_error(mm_rsp_error)
 );
 wire begin_valid,begin_ready,tri_valid,tri_ready,end_valid,end_ready;
 wire scan_start_valid,scan_start_ready,tex_valid,tex_ready;
 wire frame_done_valid,frame_done_ok;
 wire [511:0] mvp_matrix;
 wire [287:0] xyz_fp32;
 wire [191:0] uv_q16;
 wire [15:0] triangle_color;
 wire [3:0] tex_u,tex_v;
 wire [15:0] tex_rgb565;
 wire rt_clear_valid,rt_clear_ready,rt_load_valid,rt_load_ready;
 wire rt_ray_valid,rt_ray_ready,rt_rsp_valid;
 wire [2:0] rt_load_index,rt_hit_index;
 wire [143:0] rt_vertices;
 wire signed [15:0] rt_ox,rt_oy,rt_oz,rt_dx,rt_dy,rt_dz;
 wire [15:0] rt_max_t;
 wire rt_hit,rt_error;
 wire [63:0] rt_t_num,rt_t_den;
 wire [15:0] rt_scene_count;
 wire [31:0] rt_tested;
 wire [1:0] video_port;
 wire mpe_enable,mpe_invalidate,neon_enable,cull_enable,shadow_enable,shadow_hit,material_ground;
 wire [4:0] neon_red_bias,neon_blue_bias;
 wire [5:0] neon_green_bias;
 wire [31:0] fragments_passed,confirmed_writes;
 wire [31:0] mpe_demands,mpe_issued,mpe_hits,mpe_wasted,mpe_errors,mpe_stalls;
 nova_v1_host_control host (
  .clk(clk),.rst_n(rst_n),
  .mm_valid(mm_valid),.mm_ready(mm_ready),.mm_write(mm_write),
  .mm_addr(mm_addr),.mm_wdata(mm_wdata),.mm_wstrb(mm_wstrb),
  .mm_rsp_valid(mm_rsp_valid),.mm_rsp_ready(mm_rsp_ready),
  .mm_rsp_data(mm_rsp_data),.mm_rsp_error(mm_rsp_error),
  .frame_begin_valid(begin_valid),.frame_begin_ready(begin_ready),
  .triangle_valid(tri_valid),.triangle_ready(tri_ready),
  .mvp_matrix(mvp_matrix),.xyz_fp32(xyz_fp32),.uv_q16(uv_q16),
  .triangle_color(triangle_color),
  .frame_end_valid(end_valid),.frame_end_ready(end_ready),
  .frame_done_valid(frame_done_valid),.frame_done_ok(frame_done_ok),
  .scan_start_valid(scan_start_valid),.scan_start_ready(scan_start_ready),
  .tex_valid(tex_valid),.tex_ready(tex_ready),
  .tex_u(tex_u),.tex_v(tex_v),.tex_rgb565(tex_rgb565),
  .rt_clear_valid(rt_clear_valid),.rt_clear_ready(rt_clear_ready),
  .rt_load_valid(rt_load_valid),.rt_load_ready(rt_load_ready),
  .rt_load_index(rt_load_index),.rt_vertices(rt_vertices),
  .rt_ray_valid(rt_ray_valid),.rt_ray_ready(rt_ray_ready),
  .rt_ox(rt_ox),.rt_oy(rt_oy),.rt_oz(rt_oz),
  .rt_dx(rt_dx),.rt_dy(rt_dy),.rt_dz(rt_dz),.rt_max_t(rt_max_t),
  .rt_rsp_valid(rt_rsp_valid),.rt_hit(rt_hit),.rt_hit_index(rt_hit_index),
  .rt_t_num(rt_t_num),.rt_t_den(rt_t_den),.rt_error(rt_error),
  .video_port(video_port),.mpe_enable(mpe_enable),
  .mpe_invalidate(mpe_invalidate),.neon_enable(neon_enable),
  .material_ground(material_ground),.cull_enable(cull_enable),
  .shadow_enable(shadow_enable),.shadow_hit(shadow_hit),
  .neon_red_bias(neon_red_bias),.neon_green_bias(neon_green_bias),
  .neon_blue_bias(neon_blue_bias),
  .pipeline_error(pipeline_error),.frames_rendered(frames_rendered),
  .vga_underflows(vga_underflows),
  .fragments_passed(fragments_passed),.confirmed_writes(confirmed_writes),
  .mpe_hits(mpe_hits),.irq(irq)
 );
 // Ray intersection results are returned via the SAME host's register map.
 nova_v1_ttu_scene_compact #(.NTRI(8)) rt (
  .clk(clk),.rst_n(rst_n),
  .clear_valid(rt_clear_valid),.clear_ready(rt_clear_ready),
  .load_valid(rt_load_valid),.load_ready(rt_load_ready),
  .load_index(rt_load_index),.load_vertices(rt_vertices),
  .ray_valid(rt_ray_valid),.ray_ready(rt_ray_ready),
  .origin_x(rt_ox),.origin_y(rt_oy),.origin_z(rt_oz),
  .dir_x(rt_dx),.dir_y(rt_dy),.dir_z(rt_dz),.max_t(rt_max_t),
  .result_valid(rt_rsp_valid),.result_ready(1'b1),
  .result_hit(rt_hit),.result_index(rt_hit_index),
  .result_t_num(rt_t_num),.result_t_den(rt_t_den),
  .result_error(rt_error),.scene_count(rt_scene_count),
  .triangles_tested(rt_tested)
 );
 wire scan_valid,scan_ready,scan_last,scan_busy,front_valid;
 wire [10:0] scan_x;
 wire [9:0] scan_y;
 wire [15:0] scan_rgb565;
 wire [31:0] triangles_received,tiles_processed,triangles_binned;
 wire [31:0] fragments_tested,fp_operations;
 wire [15:0] triangles_stored;
 nova_v1_stage8_render_core #(.MAX_TRIANGLES(24)) render (
  .clk(clk),.rst_n(rst_n),.mpe_enable(mpe_enable),
  .mpe_invalidate(mpe_invalidate),
  .neon_enable(neon_enable),.neon_red_bias(neon_red_bias),
  .neon_green_bias(neon_green_bias),.neon_blue_bias(neon_blue_bias),
  .material_ground(material_ground),.cull_enable(cull_enable),
  .shadow_enable(shadow_enable),.shadow_hit(shadow_hit),
  .mpe_demands(mpe_demands),.mpe_issued(mpe_issued),
  .mpe_hits(mpe_hits),.mpe_wasted(mpe_wasted),
  .mpe_errors(mpe_errors),.mpe_stalls(mpe_stalls),
  .frame_begin_valid(begin_valid),.frame_begin_ready(begin_ready),
  .profile_standard(1'b1),
  .triangle_valid(tri_valid),.triangle_ready(tri_ready),
  .mvp_matrix(mvp_matrix),.xyz_fp32(xyz_fp32),
  .uv_q16(uv_q16),.triangle_color(triangle_color),
  .frame_end_valid(end_valid),.frame_end_ready(end_ready),
  .frame_done_valid(frame_done_valid),.frame_done_ready(1'b1),
  .frame_done_ok(frame_done_ok),
  .tex_valid(tex_valid),.tex_ready(tex_ready),
  .tex_u(tex_u),.tex_v(tex_v),.tex_rgb565(tex_rgb565),
  .scan_start_valid(scan_start_valid),.scan_start_ready(scan_start_ready),
  .scan_valid(scan_valid),.scan_ready(scan_ready),
  .scan_x(scan_x),.scan_y(scan_y),.scan_rgb565(scan_rgb565),
  .scan_line_last(scan_last),.scan_busy(scan_busy),
  .front_valid(front_valid),
  .mem_req_valid(mem_req_valid),.mem_req_ready(mem_req_ready),
  .mem_req_write(mem_req_write),.mem_req_addr(mem_req_addr),
  .mem_req_data(mem_req_data),
  .mem_rsp_valid(mem_rsp_valid),.mem_rsp_ready(mem_rsp_ready),
  .mem_rsp_data(mem_rsp_data),.mem_rsp_error(mem_rsp_error),
  .error(pipeline_error),.frames_rendered(frames_rendered),
  .triangles_received(triangles_received),
  .triangles_stored(triangles_stored),
  .tiles_processed(tiles_processed),.triangles_binned(triangles_binned),
  .fragments_tested(fragments_tested),.fragments_passed(fragments_passed),
  .confirmed_writes(confirmed_writes),.fp_operations(fp_operations)
 );
 wire scaled_valid,scaled_ready,scaled_last;
 wire [10:0] scaled_x;
 wire [9:0] scaled_y;
 wire [15:0] scaled_rgb565;
 nova_v1_stage10_scan_scaler scale (
  .clk(clk),.rst_n(rst_n),.enabled(OUTPUT_720P!=0),.profile_standard(1'b1),
  .s_valid(scan_valid),.s_ready(scan_ready),
  .s_x(scan_x),.s_y(scan_y),.s_rgb565(scan_rgb565),.s_last(scan_last),
  .m_valid(scaled_valid),.m_ready(scaled_ready),
  .m_x(scaled_x),.m_y(scaled_y),.m_rgb565(scaled_rgb565),
  .m_last(scaled_last),.busy(),.input_errors(),.frames_scaled()
 );
 nova_v1_video_port_mux video (
  .clk(clk),.rst_n(rst_n),.pix_clk(pix_clk),.pix_rst_n(pix_rst_n),
  .port_select(video_port),.timing_720p(OUTPUT_720P!=0),
  .scan_valid(scaled_valid),.scan_ready(scaled_ready),
  .scan_x(scaled_x),.scan_y(scaled_y),
  .scan_rgb565(scaled_rgb565),.scan_line_last(scaled_last),
  .vga_r(vga_r),.vga_g(vga_g),.vga_b(vga_b),
  .vga_hs(vga_hs),.vga_vs(vga_vs),.vga_de(vga_de),
  .hdmi_tvalid(hdmi_axis_tvalid),.hdmi_tready(hdmi_axis_tready),
  .hdmi_tdata(hdmi_axis_tdata),.hdmi_tuser(hdmi_axis_tuser),
  .hdmi_tlast(hdmi_axis_tlast),
  .dp_tvalid(dp_axis_tvalid),.dp_tready(dp_axis_tready),
  .dp_tdata(dp_axis_tdata),.dp_tuser(dp_axis_tuser),
  .dp_tlast(dp_axis_tlast),
  .vga_underflows(vga_underflows),.vga_mismatches(),.vga_refreshes()
 );
endmodule
