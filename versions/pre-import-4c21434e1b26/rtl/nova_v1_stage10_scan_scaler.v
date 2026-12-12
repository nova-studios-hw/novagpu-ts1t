`timescale 1ns/1ps
// Stage10 nearest-neighbor spatial scaler, elastic valid/ready stream.
// 640x480 -> 1280x720: horizontal x2, even source rows emitted twice,
// odd rows once. 320x180 -> 1280x720: horizontal x4, every row x4.
// One 640x16b line buffer, not an on-chip frame buffer. Scanout may stall
// while the line is repeated. This block is NOT an isochronous HDMI/VGA
// scheduler: an external timing bridge/DDR controller must guarantee pacing.
module nova_v1_stage10_scan_scaler(
 input wire clk,rst_n,input wire enabled,input wire profile_standard,
 input wire s_valid,output wire s_ready,
 input wire [10:0] s_x,input wire [9:0] s_y,
 input wire [15:0] s_rgb565,input wire s_last,
 output wire m_valid,input wire m_ready,
 output wire [10:0] m_x,output wire [9:0] m_y,
 output wire [15:0] m_rgb565,output wire m_last,
 output wire busy,output reg [31:0] input_errors,frames_scaled
);
 localparam FILL=2'd0,PREP=2'd1,EMIT=2'd2;
 reg [1:0] state;
 reg [15:0] line_ram[0:639];
 reg [9:0] source_y;
 reg [9:0] source_x;
 reg [10:0] emit_x;
 reg [9:0] next_read_addr;
 reg [9:0] emit_y;
 reg [2:0] repeats_left;
 reg [15:0] pixel_q;
 reg profile_q;
 reg [9:0] source_width;
 wire [1:0] horizontal_shift=profile_q?2'd1:2'd2;
 wire [10:0] next_x=emit_x+11'd1;
 assign s_ready=rst_n&&(!enabled?m_ready:(state==FILL));
 assign m_valid=rst_n&&(!enabled?s_valid:(state==EMIT));
 assign m_x=!enabled?s_x:emit_x;
 assign m_y=!enabled?s_y:emit_y;
 assign m_rgb565=!enabled?s_rgb565:pixel_q;
 assign m_last=!enabled?s_last:(emit_x==11'd1279);
 assign busy=enabled&&(state!=FILL||source_x!=0||source_y!=0);
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin
   state<=FILL;source_y<=0;source_x<=0;emit_x<=0;emit_y<=0;
   repeats_left<=0;pixel_q<=0;profile_q<=0;source_width<=320;
   next_read_addr<=0;
   input_errors<=0;frames_scaled<=0;
  end else if(!enabled)begin
   state<=FILL;source_y<=0;source_x<=0;emit_x<=0;emit_y<=0;
   repeats_left<=0;profile_q<=profile_standard;next_read_addr<=0;
   source_width<=profile_standard?10'd640:10'd320;
  end else case(state)
   FILL:if(s_valid&&s_ready)begin
    if(source_x==0)begin
     profile_q<=profile_standard;
     source_width<=profile_standard?10'd640:10'd320;
    end
    // Count each malformed accepted sample once, including early/missing TLAST.
    if(s_x!=source_x||s_y!=source_y||s_last!=(source_x==source_width-1'b1))
     input_errors<=input_errors+1'b1;
    line_ram[source_x]<=s_rgb565;
    if(source_x==source_width-1'b1)begin
     source_x<=0;
     repeats_left<=profile_q?(source_y[0]?3'd1:3'd2):3'd4;
     emit_x<=0;next_read_addr<=0;
     state<=PREP;
    end else source_x<=source_x+1'b1;
   end
   PREP:begin
    pixel_q<=line_ram[0];
    state<=EMIT;
   end
   EMIT:if(m_valid&&m_ready)begin
    if(emit_x==11'd1279)begin
     emit_x<=0;next_read_addr<=0;emit_y<=emit_y+1'b1;
     if(repeats_left>1)begin repeats_left<=repeats_left-1'b1;state<=PREP;end
     else begin
      if(source_y==(profile_q?10'd479:10'd179))begin
       source_y<=0;emit_y<=0;frames_scaled<=frames_scaled+1'b1;
      end else source_y<=source_y+1'b1;
      state<=FILL;
     end
    end else begin
     emit_x<=next_x;
     // Prefetch address was computed on the PRIOR accepted beat. The M9K
     // address is now registered, without halving pixel throughput.
     pixel_q<=line_ram[next_read_addr];
     next_read_addr<=(emit_x+11'd2)>>horizontal_shift;
    end
   end
   default:state<=FILL;
  endcase
 end
endmodule
