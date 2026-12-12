`timescale 1ns/1ps
module tb_scene;
 reg clk=0,rst=0,de=0,bit_in=0,vs=0,boundary=0;
 reg [10:0] x=0;reg [9:0] y=0;reg [4:0] address=0;
 wire [511:0] record;wire active,accepted,rejected;wire [3:0] count,casters;
 nova_scene_link dut(clk,rst,de,bit_in,vs,x,y,boundary,address,record,active,count,casters,accepted,rejected);
 reg [511:0] rows[0:23];
 integer i,j,accepts=0,rejects=0;
 always #5 clk=!clk;
 always @(posedge clk)begin if(accepted)accepts=accepts+1;if(rejected)rejects=rejects+1;end
 task transmit(input corrupt);
 begin
  @(negedge clk);vs=1;@(negedge clk);vs=0;
  for(i=0;i<24;i=i+1)for(j=0;j<512;j=j+1)begin
   y=i*4+2;x=j*2+1;de=1;bit_in=rows[i][511-j]^(corrupt && i==3 && j==90);@(negedge clk);
  end
  de=0;@(negedge clk);
 end endtask
 initial begin
  $readmemh("../tests/scene.hex",rows);repeat(3)@(negedge clk);rst=1;
  transmit(1);if(active||rejects!=1||accepts!=0)$fatal(1,"corruption");
  transmit(0);if(active||accepts!=1)$fatal(1,"premature swap or CRC");
  boundary=1;@(negedge clk);boundary=0;
  if(!active||count!=14||casters!=12)$fatal(1,"commit");
  for(i=0;i<23;i=i+1)begin address=i;@(negedge clk);if(record!==rows[i])$fatal(1,"row %d",i);end
  $display("PASS driver packet, CRC, boundary and all 23 data rows");$finish;
 end
endmodule
