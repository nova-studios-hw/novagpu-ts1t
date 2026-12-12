`timescale 1ns/1ps
module tb_filter;
 reg clk=0,rst=0,run=0,wr=0;reg [9:0] addr=0;reg [3:0] alpha=0;
 reg [10:0] x=0;reg [9:0] y=0;wire done,hit;
 nova_shadow_filter dut(clk,rst,run,done,wr,addr,alpha,x,y,hit);
 always #5 clk=!clk;
 integer i,j,w,rank;reg expected;
 initial begin repeat(2)@(negedge clk);rst=1;wr=1;
 for(i=0;i<1024;i=i+1)begin addr=i;alpha=(i%64>=32)?15:0;@(negedge clk);end
 wr=0;run=1;wait(done);@(negedge clk);run=0;
 for(i=0;i<64;i=i+1)for(j=0;j<512;j=j+1)begin x=64+j;y=280+i;
 w=j<248?0:j>=256?480:60*(j-248);
 rank=((j[0]^i[0])*8+i[0]*4+(j[1]^i[1])*2+i[1]);
 expected=(w>=rank*32+16||w==480);@(negedge clk);
 if(hit!==expected)$fatal(1,"filter x=%d y=%d got=%d expected=%d",x,y,hit,expected);end
 x=576;@(negedge clk);if(hit)$fatal(1,"rectangle");
 $display("PASS 32768 reconstructed receiver pixels, boundary and thresholds");$finish;end
 initial begin #1000000;$fatal(1,"timeout");end
endmodule
