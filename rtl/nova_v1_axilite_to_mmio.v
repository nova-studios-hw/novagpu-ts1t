`timescale 1ns/1ps
// AXI4-Lite 32-bit slave -> single outstanding native read/write request.
// AW and W can arrive in either order; writes take priority over reads.
// This AXI-Lite SLAVE connects to a vendor PCIe-to-AXI-Lite MASTER.
// It is not a PCIe endpoint, PHY, DMA engine or TLP parser.
module nova_v1_axilite_to_mmio (
  input wire clk,rst_n,
  input wire [11:0] s_awaddr,input wire s_awvalid,output wire s_awready,
  input wire [31:0] s_wdata,input wire [3:0] s_wstrb,
  input wire s_wvalid,output wire s_wready,
  output wire [1:0] s_bresp,output wire s_bvalid,input wire s_bready,
  input wire [11:0] s_araddr,input wire s_arvalid,output wire s_arready,
  output wire [31:0] s_rdata,output wire [1:0] s_rresp,
  output wire s_rvalid,input wire s_rready,
  output wire mm_valid,input wire mm_ready,output wire mm_write,
  output wire [11:0] mm_addr,output wire [31:0] mm_wdata,
  output wire [3:0] mm_wstrb,
  input wire mm_rsp_valid,output wire mm_rsp_ready,
  input wire [31:0] mm_rsp_data,input wire mm_rsp_error
);
  localparam COLLECT=3'd0,SEND=3'd1,WAIT=3'd2,RESP=3'd3;
  reg [2:0] state;
  reg aw_seen,w_seen,write_op;
  reg [11:0] awaddr_q,araddr_q;
  reg [31:0] wdata_q,resp_data;
  reg [3:0] wstrb_q;
  reg resp_error;
  // Do not accept AR on a cycle that starts (or continues) a write.
  assign s_awready=rst_n && state==COLLECT && !aw_seen;
  assign s_wready =rst_n && state==COLLECT && !w_seen;
  assign s_arready=rst_n && state==COLLECT && !aw_seen && !w_seen
                 && !s_awvalid && !s_wvalid;
  assign mm_valid=rst_n && state==SEND;
  assign mm_write=write_op;
  assign mm_addr=write_op?awaddr_q:araddr_q;
  assign mm_wdata=wdata_q;
  assign mm_wstrb=wstrb_q;
  assign mm_rsp_ready=rst_n && state==WAIT;
  assign s_bvalid=rst_n && state==RESP && write_op;
  assign s_bresp=resp_error?2'b10:2'b00;
  assign s_rvalid=rst_n && state==RESP && !write_op;
  assign s_rresp=resp_error?2'b10:2'b00;
  assign s_rdata=resp_data;
  always @(posedge clk) begin
    if(!rst_n)begin
      state<=COLLECT;aw_seen<=0;w_seen<=0;write_op<=0;
      awaddr_q<=0;araddr_q<=0;wdata_q<=0;wstrb_q<=0;
      resp_data<=0;resp_error<=0;
    end else case(state)
      COLLECT:begin
        if(s_awvalid&&s_awready)begin awaddr_q<=s_awaddr;aw_seen<=1;end
        if(s_wvalid&&s_wready)begin
          wdata_q<=s_wdata;wstrb_q<=s_wstrb;w_seen<=1;
        end
        if(s_arvalid&&s_arready)begin
          araddr_q<=s_araddr;write_op<=0;state<=SEND;
        end else if(aw_seen&&w_seen)begin
          write_op<=1;state<=SEND;
        end
      end
      SEND:if(mm_ready)state<=WAIT;
      WAIT:if(mm_rsp_valid&&mm_rsp_ready)begin
        resp_data<=mm_rsp_data;resp_error<=mm_rsp_error;state<=RESP;
      end
      RESP:if(write_op?s_bready:s_rready)begin
        aw_seen<=0;w_seen<=0;state<=COLLECT;
      end
      default:state<=COLLECT;
    endcase
  end
endmodule
