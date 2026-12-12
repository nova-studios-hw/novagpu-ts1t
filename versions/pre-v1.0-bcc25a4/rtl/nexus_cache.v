`timescale 1ns/1ps
// Blocking direct-mapped read cache. Byte addresses, aligned 32-bit words.
// Single outstanding transaction, no write or coherence support.
module nexus_cache #(parameter INDEX_BITS=3)(
 input wire clk,rst_n,
 input wire req_valid,output wire req_ready,input wire [31:0] req_addr,
 output reg rsp_valid,input wire rsp_ready,output reg [31:0] rsp_data,output reg rsp_error,
 output wire mem_req_valid,input wire mem_req_ready,output wire [31:0] mem_req_addr,
 input wire mem_rsp_valid,output wire mem_rsp_ready,input wire [31:0] mem_rsp_data,input wire mem_rsp_error,
 output reg [31:0] hits,misses
);
 localparam LINES=1<<INDEX_BITS;
 localparam TAG_BITS=30-INDEX_BITS;
 localparam IDLE=2'd0,SEND=2'd1,WAIT_DATA=2'd2,RESP=2'd3;
 reg [1:0] state;
 reg [LINES-1:0] valid;
 reg [TAG_BITS-1:0] tags[0:LINES-1];
 reg [31:0] words[0:LINES-1];
 reg [31:0] pending_addr;
 wire [INDEX_BITS-1:0] idx=req_addr[INDEX_BITS+1:2];
 wire [INDEX_BITS-1:0] pending_idx=pending_addr[INDEX_BITS+1:2];
 assign req_ready=rst_n&&(state==IDLE);
 assign mem_req_valid=rst_n&&(state==SEND);
 assign mem_req_addr=pending_addr;
 assign mem_rsp_ready=rst_n&&(state==WAIT_DATA);
 always @(posedge clk or negedge rst_n) begin
 if(!rst_n) begin
 state<=IDLE;valid<=0;pending_addr<=0;rsp_valid<=0;rsp_data<=0;rsp_error<=0;hits<=0;misses<=0;
 end else case(state)
 IDLE: if(req_valid) begin
 if(req_addr[1:0]!=0) begin rsp_data<=0;rsp_error<=1;rsp_valid<=1;state<=RESP;end
 else if(valid[idx] && tags[idx]==req_addr[31:INDEX_BITS+2]) begin
 hits<=hits+1; rsp_data<=words[idx];rsp_error<=0;rsp_valid<=1;state<=RESP;
 end else begin misses<=misses+1;pending_addr<=req_addr;state<=SEND;end
 end
 SEND: if(mem_req_ready) state<=WAIT_DATA;
 WAIT_DATA: if(mem_rsp_valid) begin
 if(!mem_rsp_error) begin valid[pending_idx]<=1;tags[pending_idx]<=pending_addr[31:INDEX_BITS+2];words[pending_idx]<=mem_rsp_data;end
 rsp_data<=mem_rsp_data;rsp_error<=mem_rsp_error;rsp_valid<=1;state<=RESP;
 end
 RESP: if(rsp_ready) begin rsp_valid<=0;state<=IDLE;end
 default: state<=IDLE;
 endcase
 end
endmodule
