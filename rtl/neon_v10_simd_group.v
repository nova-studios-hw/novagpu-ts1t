`timescale 1ns/1ps
// NovaGPU TS1T 1.0 alpha: 128 physically distinct pixel ALUs execute one
// 128-fragment token together. This block is NOT a complete shader/VRAM DMA.
// Inputs are 128 *independent* RGB565 pixels already staged into a tile.
// The host is responsible for staging, memory ordering and commit policy.
// One in-flight token, no new launch until the completed result is accepted.
// Lane 0 is bits [15:0] of both buses; lane 127 is bits [2047:2032].
module neon_v10_simd_group #(
  parameter LANES=128
)(
  input wire clk, rst_n,
  input wire req_valid,
  output wire req_ready,
  input wire [15:0] req_token,
  input wire [1:0] req_mode,
  input wire [LANES*16-1:0] req_pixels,
  output reg rsp_valid,
  input wire rsp_ready,
  output reg [15:0] rsp_token,
  output wire [LANES*16-1:0] rsp_pixels,
  output reg [LANES-1:0] lanes_seen,
  output reg [31:0] groups_completed,
  output reg [31:0] lane_operations,
  output reg [31:0] response_stalls,
  output reg fault
);
  localparam ST_IDLE=2'd0, ST_EXEC=2'd1, ST_HOLD=2'd2, ST_FAULT=2'd3;
  reg [1:0] state;
  reg [5:0] exec_watchdog;
  wire fire=req_valid && req_ready;
  assign req_ready=rst_n && state==ST_IDLE && !fault;
  wire [LANES-1:0] completed;
  wire [LANES-1:0] observed=lanes_seen | completed;
  genvar i;
  generate for(i=0;i<LANES;i=i+1)begin: core
    localparam [7:0] PID=i;
    neon_v09_pixel_lane u_lane(
      .clk(clk),.rst_n(rst_n),.launch(fire),
      .pixel_id(PID),.mode(req_mode),.rgb565(req_pixels[i*16+:16]),
      .valid(completed[i]),.result(rsp_pixels[i*16+:16])
    );
  end endgenerate
  always @(posedge clk)begin
    if(!rst_n)begin
      state<=ST_IDLE;exec_watchdog<=0;rsp_valid<=0;rsp_token<=0;
      lanes_seen<=0;groups_completed<=0;lane_operations<=0;
      response_stalls<=0;fault<=0;
    end else case(state)
      ST_IDLE:begin
        if(fire)begin
          rsp_token<=req_token;
          rsp_valid<=0;
          lanes_seen<=0;
          exec_watchdog<=0;
          state<=ST_EXEC;
        end
      end
      ST_EXEC:begin
        lanes_seen<=observed;
        if(&observed)begin
          rsp_valid<=1;
          if(groups_completed!=32'hffffffff)
            groups_completed<=groups_completed+1'b1;
          if(lane_operations<=32'hffffff7f)
            lane_operations<=lane_operations+LANES;
          else lane_operations<=32'hffffffff;
          state<=ST_HOLD;
        end else if(exec_watchdog==6'd31)begin
          fault<=1;state<=ST_FAULT;
        end else exec_watchdog<=exec_watchdog+1'b1;
      end
      ST_HOLD:begin
        if(rsp_ready)begin
          rsp_valid<=0;state<=ST_IDLE;
        end else if(response_stalls!=32'hffffffff)
          response_stalls<=response_stalls+1'b1;
      end
      ST_FAULT:begin
        rsp_valid<=0;state<=ST_FAULT;
      end
      default:begin
        fault<=1;rsp_valid<=0;state<=ST_FAULT;
      end
    endcase
  end
endmodule
