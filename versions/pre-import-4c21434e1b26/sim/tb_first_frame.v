`timescale 1ns/1ps
module tb_first_frame;
 reg clk=0,rst=0,vs=0;
 always #5 clk=!clk;
 lane dut(.clk(clk),.reset_n(rst),.enable_in(3'd0),.vs_in(vs),
 .hs_in(1'b0),.de_in(1'b0),.r_in(8'd0),.g_in(8'd0),.b_in(8'd0));
 integer cycles=0;
 always @(posedge clk)begin
  cycles<=cycles+1;vs<=(cycles%1237500)==0;
  if(rst && dut.rst_n && dut.state==11)$fatal(1,"fault at cycle %d angle %d",cycles,dut.angle);
  if(dut.presented==1)begin
   if(dut.core.confirmed_writes!=307200 || dut.mask===0 || (^dut.mask)===1'bx)
    $fatal(1,"writes or mask incorrect");
   $display("PASS first cube: cycles=%d writes=%d mask=%h",dut.last_render_cycles,dut.core.confirmed_writes,dut.mask);$finish;end
  if(cycles==10000000)$fatal(1,"timeout state=%d",dut.state);
 end
 initial begin repeat(5)@(negedge clk);rst=1;end
endmodule

