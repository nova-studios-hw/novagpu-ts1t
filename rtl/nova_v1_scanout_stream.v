`timescale 1ns/1ps
// Transactional video scanout, NOT HDMI/VGA timing generation.
// Lite 320x180 -> decoupled 1280x720 pixel stream (horizontal/vertical 4x).
// Standard 640x480 -> decoupled 640x480 native stream.
// Identical source pixel is cached for its four horizontal outputs. A new
// source read is performed on each repeated vertical row (no line cache).
// Output backpressure is honored; a slow RAM can slow scanout arbitrarily.
// Requires SAME clock domain as the external memory. CDC/video encoder is
// intentionally deferred to board qualification.
module nova_v1_scanout_stream #(
  parameter LITE_WIDTH=320,LITE_HEIGHT=180,
  parameter STANDARD_WIDTH=640,STANDARD_HEIGHT=480,
  parameter LITE_SCALE=4,
  parameter ENABLE_LINECACHE=0,
  parameter LITE_STRIDE=320,STANDARD_STRIDE=640
)(
  input wire clk,rst_n,
  input wire start_valid,output wire start_ready,
  input wire profile_standard,input wire [31:0] frame_id,
  input wire [31:0] front_base,
  output wire read_req_valid,input wire read_req_ready,
  output wire [31:0] read_req_addr,
  input wire read_rsp_valid,output wire read_rsp_ready,
  input wire [31:0] read_rsp_data,input wire read_rsp_error,
  output wire out_valid,input wire out_ready,
  output wire [10:0] out_x,output wire [9:0] out_y,
  output wire [15:0] out_rgb565,out_z16,
  output wire [31:0] out_frame_id,
  output wire out_line_last,out_frame_last,
  output wire busy,output reg frame_done_pulse,
  output reg [31:0] pixels_presented,frames_presented,stall_cycles,
  output reg sticky_error
);
  localparam S_IDLE=0,S_SEND=1,S_WAIT=2,S_OUT=3;
  reg [1:0] state;
  reg [10:0] x;
  reg [9:0] y;
  reg active_standard;
  reg [31:0] row_addr, pixel_addr, saved_frame_id;
  reg [31:0] sample;
  reg [9:0] cache_index;
  reg [31:0] line_cache [0:LITE_WIDTH-1];
  wire cached_row = ENABLE_LINECACHE && !active_standard &&
      ((y % LITE_SCALE) != 0);
  wire [10:0] out_width = active_standard ? STANDARD_WIDTH : LITE_WIDTH*LITE_SCALE;
  wire [9:0] out_height = active_standard ? STANDARD_HEIGHT : LITE_HEIGHT*LITE_SCALE;
  // Only lite mode reads/writes the line cache; registered index.
  // Supports the parameterized constant LITE_SCALE, including stalls.
  wire advance_source_row = active_standard || ((y+1'b1)%LITE_SCALE)==0;
  wire [31:0] next_row_addr = row_addr +
      (active_standard ? STANDARD_STRIDE*4 : LITE_STRIDE*4);
  assign start_ready=rst_n&&state==S_IDLE;
  assign busy=state!=S_IDLE;
  assign read_req_valid=rst_n&&state==S_SEND&&!cached_row;
  assign read_req_addr=pixel_addr;
  assign read_rsp_ready=rst_n&&state==S_WAIT;
  assign out_valid=rst_n&&state==S_OUT;
  assign out_x=x;assign out_y=y;
  assign out_rgb565=sample[15:0];assign out_z16=sample[31:16];
  assign out_frame_id=saved_frame_id;
  assign out_line_last=(x==out_width-1'b1);
  assign out_frame_last=out_line_last&&(y==out_height-1'b1);
  always @(posedge clk)begin
    if(!rst_n)begin
      state<=S_IDLE;x<=0;y<=0;active_standard<=0;
      row_addr<=0;pixel_addr<=0;saved_frame_id<=0;sample<=0;cache_index<=0;
      frame_done_pulse<=0;pixels_presented<=0;
      frames_presented<=0;stall_cycles<=0;sticky_error<=0;
    end else begin
      frame_done_pulse<=0;
      if((state==S_SEND&&!read_req_ready)||state==S_WAIT||
         (state==S_OUT&&!out_ready))stall_cycles<=stall_cycles+1;
      case(state)
        S_IDLE:if(start_valid&&start_ready)begin
          x<=0;y<=0;active_standard<=profile_standard;
          row_addr<=front_base;pixel_addr<=front_base;saved_frame_id<=frame_id;cache_index<=0;
          state<=S_SEND;
        end
        S_SEND:if(cached_row)begin
          sample<=line_cache[cache_index];state<=S_OUT;
        end else if(read_req_ready)state<=S_WAIT;
        S_WAIT:if(read_rsp_valid)begin
          sample<=read_rsp_error ? 32'hfffff81f : read_rsp_data;
          if(ENABLE_LINECACHE && !active_standard)
            line_cache[cache_index]<=read_rsp_error ? 32'hfffff81f : read_rsp_data;
          if(read_rsp_error)sticky_error<=1;
          state<=S_OUT;
        end
        S_OUT:if(out_ready)begin
          pixels_presented<=pixels_presented+1;
          if(out_frame_last)begin
            frames_presented<=frames_presented+1;
            frame_done_pulse<=1;
            state<=S_IDLE;
          end else if(out_line_last)begin
            x<=0;y<=y+1'b1;cache_index<=0;state<=S_SEND;
            if(advance_source_row)begin
              row_addr<=next_row_addr;pixel_addr<=next_row_addr;
            end else pixel_addr<=row_addr;
          end else begin
            x<=x+1'b1;
            cache_index<=(x+11'd1)/LITE_SCALE;
            if(active_standard || ((x+1'b1)%LITE_SCALE)==0)begin
              pixel_addr<=pixel_addr+32'd4;
              state<=S_SEND;
            end
            else state<=S_OUT;
          end
        end
        default:state<=S_IDLE;
      endcase
    end
  end
endmodule
