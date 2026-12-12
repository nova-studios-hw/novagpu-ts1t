`timescale 1ns/1ps
// One chosen scanout sink; VGA crosses GPU clk->pixel clk via async FIFO.
// Vendor HDMI/DP AXI4-Stream ports remain in GPU/core clock domain.
// The board must supply pixel clock via PLL (25.175MHz/74.25MHz nominal).
// Synchronizers on mode bits are for status/mode changed only while no scan;
// no dynamic glitch-free reconfiguration of a physical PHY is claimed.
module nova_v1_video_port_mux(
  input wire clk,rst_n,input wire pix_clk,pix_rst_n,
  input wire [1:0] port_select,input wire timing_720p,
  input wire scan_valid,output wire scan_ready,
  input wire [10:0] scan_x,input wire [9:0] scan_y,
  input wire [15:0] scan_rgb565,input wire scan_line_last,
  output wire [7:0] vga_r,vga_g,vga_b,
  output wire vga_hs,vga_vs,vga_de,
  output wire hdmi_tvalid,input wire hdmi_tready,
  output wire [23:0] hdmi_tdata,output wire hdmi_tuser,hdmi_tlast,
  output wire dp_tvalid,input wire dp_tready,
  output wire [23:0] dp_tdata,output wire dp_tuser,dp_tlast,
  output wire [31:0] vga_underflows,vga_mismatches,vga_refreshes
);
  // Async FIFO for true independent video timing domain.
  wire fifo_wready,fifo_rvalid,fifo_rready;
  wire [36:0] fifo_rdata;
  nova_v1_async_pixel_fifo #(.AW(11),.DW(37)) vga_cdc(
    .wr_clk(clk),.wr_rst_n(rst_n),
    .wr_valid(scan_valid && port_select==2'd0),
    .wr_ready(fifo_wready),
    .wr_data({scan_y,scan_x,scan_rgb565}),
    .rd_clk(pix_clk),.rd_rst_n(pix_rst_n),
    .rd_valid(fifo_rvalid),.rd_ready(fifo_rready),.rd_data(fifo_rdata)
  );
  reg [1:0] port_meta,port_pix;
  reg hd_meta,hd_pix;
  always @(posedge pix_clk or negedge pix_rst_n)begin
    if(!pix_rst_n)begin port_meta<=2'd3;port_pix<=2'd3;hd_meta<=0;hd_pix<=0;end
    else begin port_meta<=port_select;port_pix<=port_meta;
               hd_meta<=timing_720p;hd_pix<=hd_meta;end
  end
  wire [31:0] raw_underflows,raw_mismatches,raw_refreshes;
  nova_v1_video_timing vtim(
    .clk(pix_clk),.rst_n(pix_rst_n),.timing_720p(hd_pix),
    .enabled(port_pix==2'd0),
    .s_valid(fifo_rvalid),.s_ready(fifo_rready),
    .s_x(fifo_rdata[26:16]),.s_y(fifo_rdata[36:27]),
    .s_rgb565(fifo_rdata[15:0]),
    .vga_r(vga_r),.vga_g(vga_g),.vga_b(vga_b),
    .vga_hs(vga_hs),.vga_vs(vga_vs),.vga_de(vga_de),
    .active_x(),.active_y(),
    .underflows(raw_underflows),.mismatches(raw_mismatches),
    .refreshes(raw_refreshes)
  );
  nova_v1_gray_counter_cdc uerr(
    .src_clk(pix_clk),.src_count(raw_underflows),
    .dst_clk(clk),.dst_rst_n(rst_n),.dst_count(vga_underflows));
  nova_v1_gray_counter_cdc umis(
    .src_clk(pix_clk),.src_count(raw_mismatches),
    .dst_clk(clk),.dst_rst_n(rst_n),.dst_count(vga_mismatches));
  nova_v1_gray_counter_cdc uref(
    .src_clk(pix_clk),.src_count(raw_refreshes),
    .dst_clk(clk),.dst_rst_n(rst_n),.dst_count(vga_refreshes));
  wire hready,dready,hvalid,dvalid;
  wire [23:0] hdata,ddata;
  wire huser,hlast,duser,dlast;
  nova_v1_video_axis hbridge(
    .rst_n(rst_n),.in_valid(scan_valid && port_select==2'd1),
    .in_ready(hready),.in_x(scan_x),.in_y(scan_y),
    .in_rgb565(scan_rgb565),.in_line_last(scan_line_last),
    .m_axis_tvalid(hvalid),.m_axis_tready(hdmi_tready),
    .m_axis_tdata(hdata),.m_axis_tuser(huser),.m_axis_tlast(hlast)
  );
  nova_v1_video_axis dbridge(
    .rst_n(rst_n),.in_valid(scan_valid && port_select==2'd2),
    .in_ready(dready),.in_x(scan_x),.in_y(scan_y),
    .in_rgb565(scan_rgb565),.in_line_last(scan_line_last),
    .m_axis_tvalid(dvalid),.m_axis_tready(dp_tready),
    .m_axis_tdata(ddata),.m_axis_tuser(duser),.m_axis_tlast(dlast)
  );
  assign scan_ready=(port_select==0)?fifo_wready:
                    (port_select==1)?hready:
                    (port_select==2)?dready:1'b0;
  assign hdmi_tvalid=hvalid;
  assign hdmi_tdata=hdata;assign hdmi_tuser=huser;assign hdmi_tlast=hlast;
  assign dp_tvalid=dvalid;
  assign dp_tdata=ddata;assign dp_tuser=duser;assign dp_tlast=dlast;
endmodule
