`timescale 1ns/1ps
module tb_tmu;
 reg clk=0,rst=0,v=0;reg [3:0] tag=0;reg [7:0] data=0;
 wire ready,fire;wire [3:0] ft,occ;wire [7:0] a,b;
 token_matching_unit #(.NUM_SLOTS(8),.TAG_WIDTH(4),.DATA_WIDTH(8),.TIMEOUT(2))
 dut(clk,rst,tag,data,v,ready,ft,a,b,fire,occ);
 always #5 clk=!clk;
 task send(input [3:0] t,input [7:0] d);
 begin tag=t;data=d;v=1;#1;while(!ready)@(negedge clk);
 @(negedge clk);v=0;@(negedge clk);end endtask
 initial begin repeat(3)@(negedge clk);rst=1;send(0,8'h12);
 tag=4;#1;if(ready||occ!=1)$fatal(1,"alias admitted");send(0,8'h34);
 if(!fire||ft!=0||a!=8'h12||b!=8'h34||occ!=0)$fatal(1,"bad match");
 send(4,8'h66);repeat(20)@(negedge clk);if(occ!=0)$fatal(1,"timeout");
 $display("PASS TMU collision, ordered pair and timeout");$finish;end
endmodule
