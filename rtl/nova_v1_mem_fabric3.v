`timescale 1ns/1ps
// Three-client fair single-outstanding response arbiter, ONE clock domain.
// 0: vector write, 1: texture read, 2: scanout read.
// External controller must return exactly one response per accepted request.
module nova_v1_mem_fabric3(
  input wire clk,rst_n,
  input wire w_valid,output wire w_ready,
  input wire [31:0] w_addr,w_data,
  output wire w_rsp_valid,input wire w_rsp_ready,output wire w_rsp_error,
  input wire t_valid,output wire t_ready,input wire [31:0] t_addr,
  output wire t_rsp_valid,input wire t_rsp_ready,
  output wire [31:0] t_rsp_data,output wire t_rsp_error,
  input wire v_valid,output wire v_ready,input wire [31:0] v_addr,
  output wire v_rsp_valid,input wire v_rsp_ready,
  output wire [31:0] v_rsp_data,output wire v_rsp_error,
  output wire mem_req_valid,input wire mem_req_ready,
  output wire mem_req_write,output wire [31:0] mem_req_addr,mem_req_data,
  input wire mem_rsp_valid,output wire mem_rsp_ready,
  input wire [31:0] mem_rsp_data,input wire mem_rsp_error,
  output reg [31:0] write_grants,texture_grants,video_grants,completed,
  output reg protocol_error
);
  reg waiting;
  reg [1:0] owner,last_owner;
  reg [1:0] chosen;
  reg have_request;
  always @* begin
    chosen=2'd0;have_request=w_valid||t_valid||v_valid;
    case(last_owner)
      2'd0:begin
        if(t_valid)chosen=2'd1;
        else if(v_valid)chosen=2'd2;
        else chosen=2'd0;
      end
      2'd1:begin
        if(v_valid)chosen=2'd2;
        else if(w_valid)chosen=2'd0;
        else chosen=2'd1;
      end
      default:begin
        if(w_valid)chosen=2'd0;
        else if(t_valid)chosen=2'd1;
        else chosen=2'd2;
      end
    endcase
  end
  assign mem_req_valid=rst_n && !waiting && have_request;
  assign mem_req_write=(chosen==0);
  assign mem_req_addr=(chosen==0)?w_addr:((chosen==1)?t_addr:v_addr);
  assign mem_req_data=(chosen==0)?w_data:32'd0;
  assign w_ready=mem_req_valid&&mem_req_ready&&(chosen==0);
  assign t_ready=mem_req_valid&&mem_req_ready&&(chosen==1);
  assign v_ready=mem_req_valid&&mem_req_ready&&(chosen==2);
  assign w_rsp_valid=rst_n&&waiting&&(owner==0)&&mem_rsp_valid;
  assign t_rsp_valid=rst_n&&waiting&&(owner==1)&&mem_rsp_valid;
  assign v_rsp_valid=rst_n&&waiting&&(owner==2)&&mem_rsp_valid;
  assign t_rsp_data=mem_rsp_data;
  assign v_rsp_data=mem_rsp_data;
  assign w_rsp_error=mem_rsp_error;
  assign t_rsp_error=mem_rsp_error;
  assign v_rsp_error=mem_rsp_error;
  assign mem_rsp_ready=rst_n&&waiting&&
    ((owner==0)?w_rsp_ready:((owner==1)?t_rsp_ready:v_rsp_ready));
  always @(posedge clk)begin
    if(!rst_n)begin
      waiting<=0;owner<=0;last_owner<=2'd2;
      write_grants<=0;texture_grants<=0;video_grants<=0;completed<=0;
      protocol_error<=0;
    end else begin
      if(mem_rsp_valid && !waiting)protocol_error<=1;
      if(mem_req_valid && mem_req_ready)begin
        waiting<=1;owner<=chosen;
        case(chosen)
          2'd0:write_grants<=write_grants+1;
          2'd1:texture_grants<=texture_grants+1;
          2'd2:video_grants<=video_grants+1;
        endcase
      end
      if(mem_rsp_valid && mem_rsp_ready)begin
        waiting<=0;last_owner<=owner;completed<=completed+1;
      end
    end
  end
endmodule
