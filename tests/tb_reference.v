`timescale 1ns/1ps
// Shared benchmark: run the exact same TB on original and patched RTL.
// Pose 0 then pose 64 (cube quarter-turn / edge-on orientation check).
// Screen timing is a 60 Hz VS trigger; it is NOT a hardware FPS measurement.
module tb_stage18_two_swaps;
 reg clk=0,rst=0,vs=0;
 always #5 clk=~clk;
 lane dut(.clk(clk),.reset_n(rst),.enable_in(3'd0),.vs_in(vs),
  .hs_in(1'b0),.de_in(1'b0),.r_in(8'd0),.g_in(8'd0),.b_in(8'd0));
 integer cycles=0, swaps=0, writes=0, pixel_addr=0;
 integer draines=0;
 integer state_cycles[0:31],si;
 initial for(si=0;si<32;si=si+1)state_cycles[si]=0;
 reg [307199:0] seen;
 reg [31:0] hash;
 reg forced_second_pose=0;
 initial begin seen=0;hash=32'h811c9dc5;repeat(5)@(negedge clk);rst=1;end
 always @(posedge clk)begin
  cycles=cycles+1;
  if(rst && dut.rst_n)state_cycles[dut.state]=state_cycles[dut.state]+1;
  vs<=(cycles%1237500)==0;
  if(rst && dut.rst_n && dut.state==dut.FAULT)
    $fatal(1,"fault at cycle %d angle=%d",cycles,dut.angle);
  if(dut.tile_write)begin
   if(dut.tile_x>=640 || dut.tile_y>=480)$fatal(1,"out-of-range tile (%d,%d)",dut.tile_x,dut.tile_y);
   pixel_addr=dut.tile_y*640+dut.tile_x;
   if(seen[pixel_addr])$fatal(1,"duplicate pixel at %d pose %d",pixel_addr,swaps);
   seen[pixel_addr]=1;
   writes=writes+1;
   hash=(hash^({16'd0,dut.tile_rgb}^pixel_addr))*32'h01000193;
  end
  if(dut.we2)begin
   draines=draines+1;
   if(dut.address2>=614400)$fatal(1,"memory address outside double framebuffer");
   if((dut.address2>=307200) === dut.front)
    $fatal(1,"front-bank write address=%d front=%d",dut.address2,dut.front);
  end
  if(dut.swap)begin
   if(dut.we0||dut.we1||dut.we2 || dut.tile_write)
    $fatal(1,"swap while pending writes");
   if(writes!=307200 || draines!=307200)
    $fatal(1,"writes=%d drains=%d expected 307200",writes,draines);
   if(dut.core.confirmed_writes !== ((swaps+1)*307200))
    $fatal(1,"confirmed writes=%d",dut.core.confirmed_writes);
   if(dut.mask===128'd0 || (^dut.mask)===1'bx)
    $fatal(1,"invalid shadow mask pose %d",swaps);
   if(swaps==0 && dut.mask!==1024'h0000000000000000000000000000000000000000000000000000000000000000000001ffffe00000000001fffffe0000000001ffffff8000000001ffffff8000000001ffffff80000000007fffff800000000007ffff800000000000000000000000000000000000000000000000000000000000000000000000000000000000)
    $fatal(1,"first pose shadow reference changed: %h",dut.mask);
   $display("FRAME swap=%d pose=%d render_cycles=%d writes=%d drained=%d hash=%08h shadow=%032h",swaps+1,dut.angle,dut.last_render_cycles,writes,draines,hash,dut.mask);
   $display("PHASE pose=%d clear=%d load=%d prep_tri=%d prep_bounds=%d ray_coord=%d ray_wait=%d mvu_start=%d mvu_input=%d mvu_output=%d tokens=%d raster_wait=%d present=%d",
     dut.angle,state_cycles[1],state_cycles[2],state_cycles[23],state_cycles[24],
     state_cycles[3],state_cycles[5],state_cycles[20],state_cycles[21],state_cycles[22],
     state_cycles[13]+state_cycles[14]+state_cycles[15],state_cycles[9],state_cycles[10]);
   swaps=swaps+1;seen=0;writes=0;draines=0;hash=32'h811c9dc5;
   for(si=0;si<32;si=si+1)state_cycles[si]=0;
   if(swaps==2)begin $display("PASS two swaps, unique 640x480 writes, no front-bank overwrite");$finish;end
  end
  if(cycles>13000000)$fatal(1,"timeout after %d swaps",swaps);
 end
 // Override only after the first swap has committed. Both reference and fix
 // run pose 0, then pose 64, with the same stimulus and VS cadence.
 always @(negedge clk) if(swaps==1 && !forced_second_pose && dut.state==dut.POSE)begin
  dut.angle=8'd64;forced_second_pose=1;
 end
endmodule
