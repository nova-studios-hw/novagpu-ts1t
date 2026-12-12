`timescale 1ns/1ps
// Free-running VGA/CEA-720p timing generator (one pixel per clock).
// VGA 640x480 nominal 25.175MHz, negative H/V sync, 800x525 totals.
// CEA-861 1280x720 nominal 74.25MHz, positive H/V sync, 1650x750.
// Pixel clock MUST be supplied externally at the selected frequency.
// Source is a DECOPLED stream: NO frame-buffer/CDC here. If source cannot
// supply an active pixel on schedule, diagnostic magenta is displayed and
// underflow_counter increments. For a production output use a proper FIFO,
// isochronous bridge, external RAM bandwidth guarantee, and board-specific DAC.
module nova_v1_video_timing(
  input wire clk,rst_n,
  input wire timing_720p,input wire enabled,
  input wire s_valid,output wire s_ready,
  input wire [10:0] s_x,input wire [9:0] s_y,
  input wire [15:0] s_rgb565,
  output wire [7:0] vga_r,vga_g,vga_b,
  output wire vga_hs,vga_vs,vga_de,
  output wire [10:0] active_x,output wire [9:0] active_y,
  output reg [31:0] underflows,mismatches,refreshes
);
  reg [11:0] h;
  reg [10:0] v;
  reg hd_q;
  reg frame_lock;
  // Stage14S: register diagnostic events before the 32-bit counters.
  // The counters reflect an event one video clock later; pixel RGB and
  // sync timing are unchanged.
  reg underflow_pending, mismatch_pending;
  wire [11:0] hactive = hd_q ? 12'd1280 : 12'd640;
  wire [10:0] vactive = hd_q ? 11'd720 : 11'd480;
  wire [11:0] hfront  = hd_q ? 12'd110 : 12'd16;
  wire [10:0] vfront  = hd_q ? 11'd5   : 11'd10;
  wire [11:0] hsync_width = hd_q ? 12'd40 : 12'd96;
  wire [10:0] vsync_width = hd_q ? 11'd5 : 11'd2;
  wire [11:0] htotal = hd_q ? 12'd1650 : 12'd800;
  wire [10:0] vtotal = hd_q ? 11'd750 : 11'd525;
  wire active_region = h<hactive && v<vactive;
  wire hsync_active = h>=hactive+hfront && h<hactive+hfront+hsync_width;
  wire vsync_active = v>=vactive+vfront && v<vactive+vfront+vsync_width;
  wire at_origin=(h==0 && v==0);
  wire origin_available=s_valid && s_x==0 && s_y==0;
  wire taking=frame_lock || (at_origin && origin_available);
  wire drop_stale = !frame_lock && s_valid && !origin_available;
  wire coordinates_match = (s_x==h[10:0] && s_y==v[9:0]);
  wire sample_ok = enabled && active_region && taking && s_valid &&
                   coordinates_match;
  wire current_underflow = enabled && active_region &&
                           (!taking || !s_valid || !coordinates_match);
  wire current_mismatch = enabled && active_region &&
                          (drop_stale || (taking && s_valid && !coordinates_match));
  assign vga_hs = hd_q ? hsync_active : !hsync_active;
  assign vga_vs = hd_q ? vsync_active : !vsync_active;
  assign vga_de = enabled && active_region;
  assign active_x=h[10:0];
  assign active_y=v[9:0];
  // Stage7 recovery: if an old frame left stale non-origin pixels in the
  // async FIFO, discard them while unlocked. Keep a (0,0) origin pixel
  // parked until the NEXT physical frame origin, rather than deadlocking
  // forever behind a stale FIFO head.
  assign s_ready=enabled && active_region && (taking || drop_stale);
  assign vga_r=!vga_de?8'd0:sample_ok?{s_rgb565[15:11],s_rgb565[15:13]}:8'hff;
  assign vga_g=!vga_de?8'd0:sample_ok?{s_rgb565[10:5],s_rgb565[10:9]}:8'h00;
  assign vga_b=!vga_de?8'd0:sample_ok?{s_rgb565[4:0],s_rgb565[4:2]}:8'hff;
  always @(posedge clk) begin
    if(!rst_n)begin
      h<=0;v<=0;hd_q<=timing_720p;frame_lock<=0;
      underflows<=0;mismatches<=0;refreshes<=0;
      underflow_pending<=0;mismatch_pending<=0;
    end else begin
      if(h==htotal-1)begin
        h<=0;
        if(v==vtotal-1)begin
          v<=0;refreshes<=refreshes+1;frame_lock<=0;
          // The input cannot change the raster dimensions mid-scan.
          hd_q<=timing_720p;
        end else v<=v+1;
      end else h<=h+1;
      if(enabled && at_origin && origin_available)frame_lock<=1;
      if(!enabled)frame_lock<=0;
      underflow_pending<=current_underflow;
      mismatch_pending<=current_mismatch;
      if(underflow_pending)underflows<=underflows+1'b1;
      if(mismatch_pending)mismatches<=mismatches+1'b1;
    end
  end
endmodule
