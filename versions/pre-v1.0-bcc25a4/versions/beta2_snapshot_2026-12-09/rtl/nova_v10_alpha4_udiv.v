`timescale 1ns/1ps
// Exact unsigned restoring divider. W quotient bits in W clock steps.
// Dedicated sequential divider: no combinational Verilog '/' operator.
// Interface: start for one cycle while !busy; done pulses for one cycle.
module nova_v10_alpha4_udiv #(parameter W=32)(
  input wire clk, rst_n, start,
  input wire [W-1:0] numerator, denominator,
  output reg busy, done,
  output reg [W-1:0] quotient,
  output reg divide_by_zero
);
  reg [W-1:0] shifted_n, divisor;
  reg [W:0] remainder;
  reg [$clog2(W+1)-1:0] remaining;
  wire [W:0] trial = {remainder[W-1:0],shifted_n[W-1]};
  wire ge = trial >= {1'b0,divisor};
  wire [W:0] next_rem = ge ? trial - {1'b0,divisor} : trial;
  wire [W-1:0] next_quotient = {quotient[W-2:0],ge};
  always @(posedge clk) begin
    if(!rst_n) begin
      shifted_n<=0;divisor<=0;remainder<=0;remaining<=0;
      busy<=0;done<=0;quotient<=0;divide_by_zero<=0;
    end else begin
      done<=0;
      if(start && !busy) begin
        if(denominator==0) begin
          quotient<=0;divide_by_zero<=1;done<=1;
        end else begin
          shifted_n<=numerator;divisor<=denominator;remainder<=0;
          remaining<=W;quotient<=0;busy<=1;divide_by_zero<=0;
        end
      end else if(busy) begin
        remainder<=next_rem;
        shifted_n<={shifted_n[W-2:0],1'b0};
        quotient<=next_quotient;
        if(remaining==1) begin remaining<=0;busy<=0;done<=1;end
        else remaining<=remaining-1'b1;
      end
    end
  end
endmodule
