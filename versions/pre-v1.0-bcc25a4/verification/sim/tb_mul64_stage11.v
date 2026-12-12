`timescale 1ns/1ps
module tb_mul64_stage11;
 reg clk=0,rst_n=0,start=0,out_ready=0;
 always #5 clk=~clk;
 reg [63:0] a=0,b=0;
 wire ready,out_valid;
 wire [127:0] product;
 integer cases=0;
 reg [127:0] expected;
 nova_v1_mul64_serial dut(.clk(clk),.rst_n(rst_n),.start(start),
  .ready(ready),.a(a),.b(b),.out_valid(out_valid),
  .out_ready(out_ready),.product(product));
 task check(input [63:0] lhs,rhs);
  integer guard;
  begin
   @(negedge clk);
   if(!ready)$fatal(1,"serial multiplier not ready");
   a=lhs;b=rhs;expected={64'd0,lhs}*{64'd0,rhs};start=1;
   @(negedge clk);start=0;
   guard=0;
   begin: wait_product
    forever begin
     @(negedge clk);
     if(out_valid)disable wait_product;
     guard=guard+1;
     if(guard>300)$fatal(1,"serial multiplier timeout");
    end
   end
   if(product!==expected)$fatal(1,"mul %h*%h -> %h, expected %h",lhs,rhs,product,expected);
   if(ready)$fatal(1,"ready before old result consumed");
   repeat(3)@(negedge clk);
   if(!out_valid||product!==expected)$fatal(1,"output not held under backpressure");
   out_ready=1;
   @(negedge clk);out_ready=0;
   cases=cases+1;
  end
 endtask
 integer i;
 initial begin
  repeat(6)@(negedge clk);rst_n=1;
  check(64'hffffffffffffffff,64'hffffffffffffffff);
  check(64'h8000000000000000,64'h0000000000000002);
  check(64'h0000000000000000,64'hffffffffffffffff);
  check(64'h0000000000000001,64'hffffffffffffffff);
  check(64'hfedcba9876543210,64'h0123456789abcdef);
  for(i=0;i<32;i=i+1)check({$random,$random},{$random,$random});
  $display("PASS Stage11 split serial multiplier %0d vectors",cases);
  $finish;
 end
endmodule
