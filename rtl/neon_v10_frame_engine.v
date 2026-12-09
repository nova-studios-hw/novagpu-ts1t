`timescale 1ns/1ps
// 1.0 alpha: an actual 128-lane full-frame token pipeline.
// Serial fragment input -> 128-pixel staging -> 128 PARALLEL SIMD ALUs ->
// 128 sequential framebuffer writes -> commit at VS with video_path.
// Staging/retirement remain serial: this is NOT 128 pixels/clock throughput.
// PIXELS must be divisible by 128; default is 320*180 = 450 tokens/frame.
module neon_v10_frame_engine #(
  parameter PIXELS=57600, LANES=128, AW=16,
  parameter GROUPS=PIXELS/LANES,
  parameter SW=$clog2(LANES),
  parameter GW=$clog2(GROUPS+1)
)(
  input wire clk,rst_n,
  input wire start_valid,output wire start_ready,input wire [1:0] start_mode,
  input wire src_valid,output wire src_ready,input wire [15:0] src_color,
  output wire fb_valid,input wire fb_ready,
  output wire [AW-1:0] fb_addr,output wire [15:0] fb_color,
  output wire commit_valid,input wire commit_ready,
  input wire swap_pulse,output reg frame_done,
  output wire [127:0] lane_evidence,
  output wire [31:0] simd_groups,simd_lane_ops,
  output reg [31:0] accepted_pixels,written_pixels,
  output reg [31:0] frames_started,frames_committed,
  output reg [31:0] last_render_cycles,missed_deadlines,
  output reg fault
);
  localparam IDLE=3'd0,LOAD=3'd1,LAUNCH=3'd2,WAIT_SIMD=3'd3,
             DRAIN=3'd4,COMMIT=3'd5,WAIT_SWAP=3'd6,ERROR=3'd7;
  reg [2:0] state;
  reg [SW-1:0] slot;
  reg [GW-1:0] group_index;
  reg [1:0] mode;
  reg [LANES*16-1:0] tile_in, tile_out;
  reg [31:0] render_cycles;
  wire group_req_ready,group_rsp_valid,group_fault;
  wire [15:0] group_rsp_tag;
  wire [LANES*16-1:0] group_rsp_pixels;
  wire [31:0] response_stalls;
  wire [LANES-1:0] lanes_seen;
  reg [LANES-1:0] last_lane_evidence;
  assign start_ready=rst_n && !fault && state==IDLE;
  assign src_ready=rst_n && state==LOAD;
  assign fb_valid=rst_n && state==DRAIN;
  // LANES=128, GROUPS=450 -> 16-bit address, no multiplier.
  assign fb_addr=(group_index*LANES)+slot;
  assign fb_color=tile_out[slot*16+:16];
  // A frame must never be published unless all source samples were accepted
  // and all transformed pixels were written. This guards against accidental
  // state-machine changes that would otherwise publish a partial frame.
  wire frame_complete=(accepted_pixels==PIXELS && written_pixels==PIXELS);
  assign commit_valid=rst_n && state==COMMIT && frame_complete;
  assign lane_evidence=last_lane_evidence;
  wire group_req_valid=rst_n && state==LAUNCH;
  wire group_rsp_ready=rst_n && state==WAIT_SIMD &&
                       group_rsp_tag==group_index;
  neon_v10_simd_group #(.LANES(LANES)) group128(
    .clk(clk),.rst_n(rst_n),.req_valid(group_req_valid),
    .req_ready(group_req_ready),.req_token(group_index),
    .req_mode(mode),.req_pixels(tile_in),
    .rsp_valid(group_rsp_valid),.rsp_ready(group_rsp_ready),
    .rsp_token(group_rsp_tag),.rsp_pixels(group_rsp_pixels),
    .lanes_seen(lanes_seen),.groups_completed(simd_groups),
    .lane_operations(simd_lane_ops),.response_stalls(response_stalls),
    .fault(group_fault)
  );
  always @(posedge clk)begin
    if(!rst_n)begin
      state<=IDLE;slot<=0;group_index<=0;mode<=0;
      tile_in<=0;tile_out<=0;last_lane_evidence<=0;
      accepted_pixels<=0;written_pixels<=0;
      frames_started<=0;frames_committed<=0;
      render_cycles<=0;last_render_cycles<=0;missed_deadlines<=0;
      fault<=0;frame_done<=0;
    end else begin
      frame_done<=0;
      if(state!=IDLE && state!=WAIT_SWAP && state!=ERROR && render_cycles!=32'hffffffff)
        render_cycles<=render_cycles+1'b1;
      if(group_fault)begin fault<=1;state<=ERROR;end
      else case(state)
        IDLE:if(start_valid && start_ready)begin
          mode<=start_mode;slot<=0;group_index<=0;render_cycles<=0;
          last_lane_evidence<=0;
          accepted_pixels<=0;written_pixels<=0;
          if(frames_started!=32'hffffffff)frames_started<=frames_started+1'b1;
          state<=LOAD;
        end
        LOAD:if(src_valid && src_ready)begin
          tile_in[slot*16+:16]<=src_color;
          accepted_pixels<=accepted_pixels+1'b1;
          if(slot==LANES-1)begin slot<=0;state<=LAUNCH;end
          else slot<=slot+1'b1;
        end
        LAUNCH:if(group_req_ready)state<=WAIT_SIMD;
        WAIT_SIMD:if(group_rsp_valid)begin
          if(group_rsp_tag!=group_index || lanes_seen!={LANES{1'b1}})begin
            fault<=1;state<=ERROR;
          end else begin
            tile_out<=group_rsp_pixels;
            last_lane_evidence<=lanes_seen;
            slot<=0;state<=DRAIN;
          end
        end
        DRAIN:if(fb_valid && fb_ready)begin
          written_pixels<=written_pixels+1'b1;
          if(slot==LANES-1)begin
            slot<=0;
            if(group_index==GROUPS-1)state<=COMMIT;
            else begin group_index<=group_index+1'b1;state<=LOAD;end
          end else slot<=slot+1'b1;
        end
        COMMIT:if(!frame_complete)begin
          fault<=1;state<=ERROR;
        end else if(commit_ready)begin
          last_render_cycles<=render_cycles;
          if(render_cycles>32'd1237500 && missed_deadlines!=32'hffffffff)
            missed_deadlines<=missed_deadlines+1'b1;
          if(frames_committed!=32'hffffffff)
            frames_committed<=frames_committed+1'b1;
          state<=WAIT_SWAP;
        end
        WAIT_SWAP:if(swap_pulse)begin
          frame_done<=1;state<=IDLE;
        end
        ERROR:state<=ERROR;
        default:begin fault<=1;state<=ERROR;end
      endcase
    end
  end
endmodule
