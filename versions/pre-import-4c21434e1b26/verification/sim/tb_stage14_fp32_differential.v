`timescale 1ns/1ps
// Throughput/latency may differ, but ordered results for 64 transactions
// must be bit-exact, including special values and signed zeros.
module tb_stage14_fp32_differential;
 reg clk=0;always #5 clk=~clk;
 reg rst_n=0,in_valid=0,multiply=0;
 reg [31:0] a=0,b=0;
 wire ory,nry,ov,nv;
 wire [31:0] ores,nres;
 reg [31:0] old_trace[0:127],new_trace[0:127];
 integer old_n=0,new_n=0,i;
 neon_fp32_v076_ref14 old_u(
  .clk(clk),.rst_n(rst_n),.in_valid(in_valid),.in_ready(ory),
  .multiply(multiply),.a(a),.b(b),.out_valid(ov),.out_ready(1'b1),.result(ores));
 neon_fp32_v076 new_u(
  .clk(clk),.rst_n(rst_n),.in_valid(in_valid),.in_ready(nry),
  .multiply(multiply),.a(a),.b(b),.out_valid(nv),.out_ready(1'b1),.result(nres));
 always @(posedge clk)if(rst_n)begin
  if(ov)begin old_trace[old_n]=ores;old_n=old_n+1;end
  if(nv)begin new_trace[new_n]=nres;new_n=new_n+1;end
 end
 task send_fp;
  input [31:0] aa,bb;input mul;
  begin
   @(negedge clk);while(!(ory&&nry))@(negedge clk);
   a=aa;b=bb;multiply=mul;in_valid=1;
   @(negedge clk);in_valid=0;
  end
 endtask
 initial begin
  repeat(5)@(negedge clk);rst_n=1;
  send_fp(32'h3f800000,32'h40000000,0);
  send_fp(32'h7f800000,32'hff800000,0);
  send_fp(32'h7fc00000,32'h3f000000,1);
  send_fp(32'h80000000,32'h00000000,0);
  send_fp(32'h00000001,32'h3f000000,1);
  send_fp(32'h00000000,32'h7f800000,1);
  for(i=6;i<64;i=i+1)
   send_fp(32'h80000001^(32'h05e21bc9*i),32'h3f800000^(32'h00012345*i),(i%3)==0);
  wait(old_n==64&&new_n==64);#1;
  for(i=0;i<64;i=i+1)if(old_trace[i]!==new_trace[i])
    $fatal(1,"FP32 diff at %0d old=%h new=%h",i,old_trace[i],new_trace[i]);
  $display("PASS stage14 FP32 differential: 64 ordered results");$finish;
 end
 initial begin #10000000;$fatal(1,"TIMEOUT FP32 diff");end
endmodule
