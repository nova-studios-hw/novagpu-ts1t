`timescale 1ns/1ps
module tb_vga;
 reg clk=0,rst=0;always #5 clk=!clk;
 wire [10:0] x;wire [9:0] y;wire de,hs,vs,ready;
 wire [7:0] red;wire [31:0] misses,under;
 nova_v1_video_timing dut(.clk(clk),.rst_n(rst),.timing_720p(1'b0),.enabled(1'b1),
 .s_valid(1'b1),.s_ready(ready),.s_x(x),.s_y(y),.s_rgb565(16'hf800),
 .vga_r(red),.vga_hs(hs),.vga_vs(vs),.vga_de(de),.active_x(x),.active_y(y),
 .underflows(under),.mismatches(misses));
 integer n,active=0,sync_h=0,sync_v=0;
 initial begin repeat(3)@(negedge clk);rst=1;
 for(n=0;n<420000;n=n+1)begin
  if(de)begin active=active+1;if(!ready||red!=255)$fatal(1,"sample");end
  if(!hs)sync_h=sync_h+1;if(!vs)sync_v=sync_v+1;@(negedge clk);
 end
 if(active!=307200||sync_h!=96*525||sync_v!=2*800||under||misses)$fatal(1,"timing");
 $display("PASS VGA 640x480 800x525, sync widths and full active raster");$finish;
 end
endmodule
