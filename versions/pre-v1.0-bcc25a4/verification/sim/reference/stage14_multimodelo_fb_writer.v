`timescale 1ns/1ps
// Durable 32-bit word framebuffer writer; each readout sample (including
// background) becomes {Z16,RGB565} at back_base + 4*(y*stride+x).
// A write is not complete until an external response handshake arrives.
module nova_v1_stage8_fb_writer_ref14(
 input wire clk,rst_n,input wire profile_standard,input wire [31:0] back_base,
 input wire pixel_valid,output wire pixel_ready,
 input wire [9:0] pixel_x,input wire [8:0] pixel_y,
 input wire [15:0] pixel_color,pixel_z,input wire pixel_in_bounds,
 output wire mem_req_valid,input wire mem_req_ready,
 output wire [31:0] mem_req_addr,mem_req_data,
 input wire mem_rsp_valid,output wire mem_rsp_ready,
 input wire mem_rsp_error,
 output wire idle,output reg error,output reg [31:0] writes_confirmed
);
 localparam IDLE=2'd0,SEND=2'd1,WAIT=2'd2;
 reg [1:0] state;
 reg [31:0] addr,data;
 assign idle=(state==IDLE);
 assign pixel_ready=rst_n&&state==IDLE;
 assign mem_req_valid=rst_n&&state==SEND;
 assign mem_req_addr=addr;
 assign mem_req_data=data;
 assign mem_rsp_ready=rst_n&&state==WAIT;
 always @(posedge clk)begin
  if(!rst_n)begin state<=IDLE;addr<=0;data<=0;error<=0;writes_confirmed<=0;end
  else case(state)
   IDLE:if(pixel_valid&&pixel_ready&&pixel_in_bounds)begin
     addr<=back_base+(({23'd0,pixel_y}*(profile_standard?32'd640:32'd320))+
                       {22'd0,pixel_x})*4;
     data<={pixel_z,pixel_color};
     state<=SEND;
   end
   SEND:if(mem_req_ready)state<=WAIT;
   WAIT:if(mem_rsp_valid)begin
     if(mem_rsp_error)error<=1;
     writes_confirmed<=writes_confirmed+1'b1;
     state<=IDLE;
   end
   default:state<=IDLE;
  endcase
 end
endmodule
