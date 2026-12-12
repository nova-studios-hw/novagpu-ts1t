`timescale 1ns/1ps
// Hold the scene sequencer in its idle texture-init state until the image arrives.
// The complete-frame test separately exercises the normal swap without a force.
module tb_host_ingress;
 reg clk=0,rst=0,vs=0,de=0;reg [7:0] red=0;
 reg [511:0] rows[0:23];
 lane dut(.clk(clk),.reset_n(rst),.enable_in(3'd0),.vs_in(vs),.hs_in(1'b0),.de_in(de),
          .r_in(red),.g_in(red),.b_in(red));
 always #5 clk=!clk;
 integer x,y,cycles=0;
 always @(posedge clk)begin cycles=cycles+1;
  if(cycles==300000)$fatal(1,"ingress timeout state=%d row=%d",dut.state,dut.scene_row);
  if(dut.state==dut.FAULT)$fatal(1,"controller fault");
 end
 initial begin
  $readmemh("../tests/scene.hex",rows);
  force dut.state=5'd12;repeat(4)@(negedge clk);rst=1;
  repeat(6)@(negedge clk);vs=1;@(negedge clk);vs=0;
  for(y=0;y<96;y=y+1)begin
   for(x=0;x<1024;x=x+1)begin de=1;red={8{rows[y/4][511-x/2]}};@(negedge clk);end
   de=0;repeat(2)@(negedge clk);
  end
  if(dut.host_link.pending!==1)$fatal(1,"no packet crc=%h row=%d x=%d y=%d",dut.host_link.crc,dut.host_link.expected_row,dut.x,dut.y);
  release dut.state;
  wait(dut.scene_active);wait(dut.state==dut.LOAD);
  if(dut.ray_tri!==rows[1][447:304])$fatal(1,"caster mismatch");
  if(dut.scene_matrix!==rows[0])$fatal(1,"projection mismatch");
  wait(dut.state==dut.TRIANGLE);
  if(dut.submitted_geometry!==rows[1][287:0]||dut.exposure!=4)$fatal(1,"submission");
  $display("PASS live video input through CRC, bank, texture, TTU and first GPU submission");$finish;
 end
endmodule
