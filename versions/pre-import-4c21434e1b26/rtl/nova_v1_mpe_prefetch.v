`timescale 1ns/1ps
// Stage 6 MPE: optional, ONE-word stride-prefetcher on READ-ONLY TMU traffic.
// Demand requests have priority over a not-yet-issued speculation.
// The memory contract remains exactly one response per accepted demand.
// Only cache reads in [BASE,BASE+BYTES); writes never enter this port.
// A live speculative request cannot be canceled after issue: demand may stall.
// All counters are observations, NOT an implied speedup.
module nova_v1_mpe_prefetch #(
  parameter [31:0] BASE=32'h01000000,
  parameter [31:0] BYTES=32'd1024
)(
  input wire clk,rst_n,enable,invalidate,
  input wire req_valid,output wire req_ready,input wire [31:0] req_addr,
  output wire rsp_valid,input wire rsp_ready,
  output wire [31:0] rsp_data,output wire rsp_error,
  output wire mem_req_valid,input wire mem_req_ready,
  output wire [31:0] mem_req_addr,
  input wire mem_rsp_valid,output wire mem_rsp_ready,
  input wire [31:0] mem_rsp_data,input wire mem_rsp_error,
  output reg [31:0] demand_misses,prefetch_issued,prefetch_hits,
  output reg [31:0] prefetch_wasted,prefetch_errors,demand_stalls
);
  localparam IDLE=3'd0,DEM_SEND=3'd1,DEM_WAIT=3'd2,
             RESP=3'd3,SPEC_SEND=3'd4,SPEC_WAIT=3'd5;
  reg [2:0] state;
  reg [31:0] current_addr,local_rsp,buffer_addr,buffer_data;
  reg local_err,buffer_valid,candidate_valid,seen,have_stride,cancel_spec;
  reg [31:0] candidate_addr,last_addr;
  reg signed [32:0] stride;
  reg [1:0] confidence;
  wire in_range=(req_addr[1:0]==0) && req_addr>=BASE &&
                req_addr<(BASE+BYTES);
  wire hit=enable && !invalidate && in_range && buffer_valid &&
           buffer_addr==req_addr;
  wire signed [32:0] delta=$signed({1'b0,req_addr})-
                              $signed({1'b0,last_addr});
  // A candidate is accepted only when delta equals the registered stride.
  wire signed [33:0] next_pred=$signed({2'b00,req_addr})+
                               $signed({stride[32],stride});
  wire can_predict=next_pred>=$signed({2'b00,BASE}) &&
      next_pred<$signed({2'b00,(BASE+BYTES)}) &&
      (next_pred[1:0]==2'b00) && stride!=0;
  assign req_ready=rst_n && state==IDLE;
  assign rsp_valid=rst_n && state==RESP;
  assign rsp_data=local_rsp;
  assign rsp_error=local_err;
  assign mem_req_valid=rst_n && (state==DEM_SEND ||
                                state==SPEC_SEND);
  assign mem_req_addr=current_addr;
  assign mem_rsp_ready=rst_n && (state==DEM_WAIT || state==SPEC_WAIT);
  always @(posedge clk) begin
    if(!rst_n) begin
      state<=IDLE;current_addr<=0;local_rsp<=0;local_err<=0;
      buffer_addr<=0;buffer_data<=0;buffer_valid<=0;
      candidate_valid<=0;candidate_addr<=0;seen<=0;have_stride<=0;
      last_addr<=0;stride<=0;confidence<=0;cancel_spec<=0;
      demand_misses<=0;prefetch_issued<=0;prefetch_hits<=0;
      prefetch_wasted<=0;prefetch_errors<=0;demand_stalls<=0;
    end else begin
      if(req_valid && !req_ready)demand_stalls<=demand_stalls+1;
      if(!enable || invalidate)begin
        buffer_valid<=0;candidate_valid<=0;seen<=0;
        have_stride<=0;confidence<=0;
        if(state==SPEC_WAIT)cancel_spec<=1;
      end
      case(state)
        IDLE: if(req_valid && req_ready)begin
          candidate_valid<=0;
          if(enable && in_range)begin
            if(seen)begin
              if(have_stride && delta==stride)begin
                if(confidence!=2'd3)confidence<=confidence+1'b1;
                if(confidence>=1 && can_predict)begin
                  candidate_valid<=1;candidate_addr<=next_pred[31:0];
                end
              end else begin stride<=delta;have_stride<=1;confidence<=1;end
            end else begin have_stride<=0;confidence<=0;end
            seen<=1;last_addr<=req_addr;
          end else begin seen<=0;have_stride<=0;confidence<=0;end
          if(hit)begin
            prefetch_hits<=prefetch_hits+1;
            buffer_valid<=0;local_rsp<=buffer_data;local_err<=0;
            state<=RESP;
          end else begin
            if(buffer_valid && enable)begin
              buffer_valid<=0;prefetch_wasted<=prefetch_wasted+1;
            end
            demand_misses<=demand_misses+1;
            current_addr<=req_addr;state<=DEM_SEND;
          end
        end else if(enable && candidate_valid && !invalidate)begin
          current_addr<=candidate_addr;candidate_valid<=0;
          cancel_spec<=0;state<=SPEC_SEND;
        end
        DEM_SEND:if(mem_req_ready)state<=DEM_WAIT;
        DEM_WAIT:if(mem_rsp_valid && mem_rsp_ready)begin
          local_rsp<=mem_rsp_data;local_err<=mem_rsp_error;state<=RESP;
        end
        RESP:if(rsp_ready)state<=IDLE;
        // Once valid is presented, never withdraw it under backpressure.
        // Pending demand waits until the speculative response completes.
        SPEC_SEND:if(mem_req_ready)begin
            prefetch_issued<=prefetch_issued+1;state<=SPEC_WAIT;
          end
        SPEC_WAIT:if(mem_rsp_valid && mem_rsp_ready)begin
          if(mem_rsp_error)prefetch_errors<=prefetch_errors+1;
          else if(enable && !cancel_spec && !invalidate)begin
            if(buffer_valid)prefetch_wasted<=prefetch_wasted+1;
            buffer_addr<=current_addr;buffer_data<=mem_rsp_data;
            buffer_valid<=1;
          end else prefetch_wasted<=prefetch_wasted+1;
          state<=IDLE;cancel_spec<=0;
        end
        default:state<=IDLE;
      endcase
    end
  end
endmodule
