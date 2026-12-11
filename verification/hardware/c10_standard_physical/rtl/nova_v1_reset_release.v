`timescale 1ns/1ps
// Asynchronous assertion, synchronous deassertion for a single clock domain.
// External reset remains a board-specific asynchronous input; recovery/removal
// and actual pin timing still require the physical board integration review.
module nova_v1_reset_release #(
  parameter STAGES=3
)(
  input wire clk,
  input wire ext_rst_n,
  output wire local_rst_n
);
  (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED" *)
  reg [STAGES-1:0] release_pipe;
  always @(posedge clk or negedge ext_rst_n) begin
    if (!ext_rst_n)
      release_pipe <= {STAGES{1'b0}};
    else
      release_pipe <= {release_pipe[STAGES-2:0], 1'b1};
  end
  assign local_rst_n = release_pipe[STAGES-1];
endmodule
