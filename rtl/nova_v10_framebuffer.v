`timescale 1ns/1ps
// NovaGPU 1.0 alpha: tear-free RGB565 320x180 *double color buffer*.
// Writer always targets the BACK bank; scanout always reads the FRONT bank.
// Committing a completed frame blocks further writes until the next VS edge.
// This module does not implement depth, shading or tile DMA.
// Memory arrays are deliberately NOT reset, allowing Quartus M9K inference.
module nova_v10_framebuffer #(
  parameter WIDTH=320, HEIGHT=180, AW=16
)(
  input wire clk,rst_n,
  input wire wr_valid,output wire wr_ready,
  input wire [AW-1:0] wr_addr,input wire [15:0] wr_color,
  input wire commit_valid,output wire commit_ready,
  input wire vsync,
  input wire scan_en,input wire [AW-1:0] scan_addr,
  output wire [15:0] scan_color,
  output reg front_valid, output reg swap_pulse,
  output reg pending,output reg [31:0] presented_frames,repeated_vsyncs,
  output reg address_fault
);
  localparam WORDS=WIDTH*HEIGHT;
  reg front_sel,vs_d;
  wire swap_edge=vsync && !vs_d;
  // An invalid write must NOT be acknowledged: otherwise the upstream frame
  // engine would count a pixel that never reached SRAM and could commit it.
  assign wr_ready=rst_n && !pending && !commit_valid && (wr_addr<WORDS);
  assign commit_ready=rst_n && !pending;
  wire write_fire=wr_valid && wr_ready;
  reg [15:0] qa,qb;
  (* ramstyle="M9K", ram_style="block" *) reg [15:0] bank_a[0:WORDS-1];
  (* ramstyle="M9K", ram_style="block" *) reg [15:0] bank_b[0:WORDS-1];
  always @(posedge clk)begin
    // One independent read or write operation per physical SRAM bank per edge.
    if(write_fire && front_sel)bank_a[wr_addr]<=wr_color;
    if(write_fire && !front_sel)bank_b[wr_addr]<=wr_color;
    if(scan_en && scan_addr<WORDS && front_sel)qb<=bank_b[scan_addr];
    if(scan_en && scan_addr<WORDS && !front_sel)qa<=bank_a[scan_addr];
  end
  assign scan_color=front_sel ? qb:qa;
  always @(posedge clk)begin
    if(!rst_n)begin
      front_sel<=0;vs_d<=0;front_valid<=0;
      swap_pulse<=0;pending<=0;presented_frames<=0;repeated_vsyncs<=0;
      address_fault<=0;
    end else begin
      vs_d<=vsync;
      swap_pulse<=0;
      if(wr_valid && !pending && wr_addr>=WORDS)address_fault<=1;
      if(commit_valid && commit_ready) pending<=1;
      if(swap_edge && !pending && front_valid && repeated_vsyncs!=32'hffffffff)
        repeated_vsyncs<=repeated_vsyncs+1'b1;
      if(swap_edge && pending)begin
        front_sel<=!front_sel;
        pending<=0;front_valid<=1;swap_pulse<=1;
        if(presented_frames!=32'hffffffff)
          presented_frames<=presented_frames+1'b1;
      end
    end
  end
endmodule
