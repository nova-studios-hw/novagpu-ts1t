`timescale 1ns/1ps
// One-way sampled Gray counter, for status / diagnostics only.
// Source counter must be monotonic (and at most one increment/src clock).
// Does NOT transfer control or individual events losslessly.
module nova_v1_gray_counter_cdc(
 input wire src_clk,input wire [31:0] src_count,
 input wire dst_clk,dst_rst_n,
 output reg [31:0] dst_count
);
 wire [31:0] src_gray=src_count^(src_count>>1);
 reg [31:0] meta_gray,sync_gray;
 integer j;
 reg [31:0] translated;
 always @* begin
   translated[31]=sync_gray[31];
   for(j=30;j>=0;j=j-1)translated[j]=translated[j+1]^sync_gray[j];
 end
 always @(posedge dst_clk or negedge dst_rst_n)begin
   if(!dst_rst_n)begin meta_gray<=0;sync_gray<=0;dst_count<=0;end
   else begin
     meta_gray<=src_gray;sync_gray<=meta_gray;
     dst_count<=translated;
   end
 end
endmodule
