`timescale 1ns/1ps
// Independent-clock async pixel FIFO, Gray-coded pointers + 2FF sync.
// Depth=2^AW; one slot reserved by conservative full detection.
// Word holds RGB565 + X/Y. Independent synchronous RAM ports infer block RAM.
// Read ahead at the next pointer keeps the valid/ready show-ahead interface.
// Neither reset nor multi-clock timing constraints are optional.
module nova_v1_async_pixel_fifo #(parameter AW=11,DW=37)(
  input wire wr_clk,wr_rst_n,
  input wire wr_valid,output wire wr_ready,input wire [DW-1:0] wr_data,
  input wire rd_clk,rd_rst_n,
  output wire rd_valid,input wire rd_ready,output reg [DW-1:0] rd_data
);
  localparam DEPTH=(1<<AW);
  reg [DW-1:0] mem [0:DEPTH-1];
  reg [AW:0] wbin,wgray,rbin,rgray;
  reg [AW:0] rgray_w1,rgray_w2,wgray_r1,wgray_r2;
  wire [AW:0] wbin_plus1=wbin+1'b1;
  wire [AW:0] wgray_plus1=wbin_plus1^(wbin_plus1>>1);
  wire full = (wgray_plus1=={~rgray_w2[AW:AW-1],rgray_w2[AW-2:0]});
  wire empty = (rgray==wgray_r2);
  assign wr_ready=wr_rst_n&&!full;
  assign rd_valid=rd_rst_n&&!empty;
  wire wfire=wr_valid&&wr_ready;
  wire rfire=rd_valid&&rd_ready;
  wire [AW:0] wbin_next=wbin+{{AW{1'b0}},wfire};
  wire [AW:0] rbin_next=rbin+{{AW{1'b0}},rfire};
  // RAM contents have no reset; synchronized pointers determine valid data.
  always @(posedge wr_clk)begin
    if(wfire)mem[wbin[AW-1:0]]<=wr_data;
  end
  always @(posedge rd_clk)begin
    rd_data<=mem[rbin_next[AW-1:0]];
  end
  always @(posedge wr_clk or negedge wr_rst_n)begin
    if(!wr_rst_n)begin wbin<=0;wgray<=0;rgray_w1<=0;rgray_w2<=0;end
    else begin
      rgray_w1<=rgray;rgray_w2<=rgray_w1;
      wbin<=wbin_next;wgray<=wbin_next^(wbin_next>>1);
    end
  end
  always @(posedge rd_clk or negedge rd_rst_n)begin
    if(!rd_rst_n)begin rbin<=0;rgray<=0;wgray_r1<=0;wgray_r2<=0;end
    else begin
      wgray_r1<=wgray;wgray_r2<=wgray_r1;
      rbin<=rbin_next;rgray<=rbin_next^(rbin_next>>1);
    end
  end
endmodule
