`timescale 1ns/1ps
// Board-neutral physical VIDEO SMOKE TEST (not the NovaGPU renderer).
// Requires an ACTUAL 74.25 MHz clock and an EXTERNAL RGB DAC/parallel sink.
// The 480-line source test image is mapped 640x480 -> 1280x720 (2x horizontal,
// repeat-even rows vertically). Timing is 1650x750 60Hz at 74.25 MHz.
// Outputs are registered together so pixel RGB, HS, VS and DE stay aligned.
module nova_v1_std_720p_bringup (
  input wire pix_clk,
  input wire ext_rst_n,
  output reg [7:0] vga_r,
  output reg [7:0] vga_g,
  output reg [7:0] vga_b,
  output reg vga_hs,
  output reg vga_vs,
  output reg vga_de
);
  wire pix_rst_n;
  nova_v1_reset_release #(.STAGES(3)) reset_video (
    .clk(pix_clk), .ext_rst_n(ext_rst_n), .local_rst_n(pix_rst_n)
  );

  wire [10:0] raster_x;
  wire [9:0] raster_y;
  reg [9:0] source_y;
  reg [1:0] row_phase;
  // Consume 720 output rows from exactly 480 640-pixel source rows.
  // On row boundaries: 0,0,1,2,2,3,...,478,478,479.
  always @(posedge pix_clk) begin
    if (!pix_rst_n) begin
      source_y <= 10'd0;
      row_phase <= 2'd0;
    end else if (raster_x == 11'd1649) begin
      if (raster_y == 10'd749) begin
        source_y <= 10'd0;
        row_phase <= 2'd0;
      end else if (raster_y < 10'd719) begin
        if (row_phase == 2'd0) begin
          row_phase <= 2'd1;
        end else if (row_phase == 2'd1) begin
          row_phase <= 2'd2;
          source_y <= source_y + 1'b1;
        end else begin
          row_phase <= 2'd0;
          source_y <= source_y + 1'b1;
        end
      end
    end
  end
  wire [9:0] source_x = raster_x[10:1];
  reg [15:0] bar_rgb565;
  always @* begin
    if      (source_x < 10'd80)  bar_rgb565 = 16'hffff;
    else if (source_x < 10'd160) bar_rgb565 = 16'hffe0;
    else if (source_x < 10'd240) bar_rgb565 = 16'h07ff;
    else if (source_x < 10'd320) bar_rgb565 = 16'h07e0;
    else if (source_x < 10'd400) bar_rgb565 = 16'hf81f;
    else if (source_x < 10'd480) bar_rgb565 = 16'hf800;
    else if (source_x < 10'd560) bar_rgb565 = 16'h001f;
    else                         bar_rgb565 = 16'h0000;
  end
  wire grid = (source_x[5:0] == 6'd0) || (source_y[5:0] == 6'd0);
  wire crosshair = (source_x == 10'd320) || (source_y == 10'd240);
  wire [15:0] pattern_rgb565 = crosshair ? 16'hffff :
                                  grid ? 16'h0000 : bar_rgb565;
  wire [7:0] raw_r,raw_g,raw_b;
  wire raw_hs,raw_vs,raw_de;
  wire sample_ready_unused;
  wire [31:0] underflows_unused,mismatches_unused,refreshes_unused;
  nova_v1_video_timing timing (
    .clk(pix_clk),.rst_n(pix_rst_n),.timing_720p(1'b1),.enabled(1'b1),
    .s_valid(1'b1),.s_ready(sample_ready_unused),
    .s_x(raster_x),.s_y(raster_y),.s_rgb565(pattern_rgb565),
    .vga_r(raw_r),.vga_g(raw_g),.vga_b(raw_b),
    .vga_hs(raw_hs),.vga_vs(raw_vs),.vga_de(raw_de),
    .active_x(raster_x),.active_y(raster_y),
    .underflows(underflows_unused),.mismatches(mismatches_unused),
    .refreshes(refreshes_unused)
  );
  always @(posedge pix_clk) begin
    if (!pix_rst_n) begin
      vga_r <= 8'd0;vga_g <= 8'd0;vga_b <= 8'd0;
      vga_hs <= 1'b0;vga_vs <= 1'b0;vga_de <= 1'b0;
    end else begin
      vga_r <= raw_r;vga_g <= raw_g;vga_b <= raw_b;
      vga_hs <= raw_hs;vga_vs <= raw_vs;vga_de <= raw_de;
    end
  end
endmodule
