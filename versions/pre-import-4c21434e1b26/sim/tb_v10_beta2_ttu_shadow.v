`timescale 1ns/1ps
// Full mathematical TTU ray-mask equivalence: 280 rays x 12 cube faces,
// two yaw phases. Golden data comes from independent Python integer oracle.
// Run Icarus with CWD boards/fpga_vision (ROM and golden files there).
module tb_v10_beta2_ttu_shadow;
 reg clk=0; always #5 clk=~clk;
 reg rst_n=0,start=0,lookup_req=0;
 reg [287:0] cube_vertices=0;
 reg [8:0] lookup_x=0;
 reg [7:0] lookup_y=0;
 wire lookup_hit,ready,done,fault;
 wire [31:0] rays_traced,triangles_tested,shadow_samples;
 reg [35:0] vertices0[0:7],vertices2[0:7];
 reg golden0[0:279],golden2[0:279];
 integer cycles=0,gi,gy,k,found;
 nova_v10_beta2_ttu_shadow dut(
  .clk(clk),.rst_n(rst_n),.start(start),.cube_vertices(cube_vertices),
  .lookup_req(lookup_req),.lookup_x(lookup_x),.lookup_y(lookup_y),
  .lookup_hit(lookup_hit),.ready(ready),.done(done),.fault(fault),
  .rays_traced(rays_traced),.triangles_tested(triangles_tested),
  .shadow_samples(shadow_samples)
 );
 always @(posedge clk)begin
  cycles<=cycles+1;
  if(cycles>1400000)$fatal(1,"TTU watchdog simulation timeout");
  if(rst_n && fault)$fatal(1,"TTU raised fault");
 end
 task run_phase;
  input integer phase;
  input integer expected_tests;
  integer i,x,y,count;
  begin
   @(negedge clk);
   for(i=0;i<8;i=i+1)
    cube_vertices[i*36+:36]=(phase==0)?vertices0[i]:vertices2[i];
   if(!ready)$fatal(1,"TTU not ready before phase=%0d",phase);
   start=1;
   @(negedge clk);start=0;
   wait(done);
   #1;
   if(rays_traced!=280 || triangles_tested!=expected_tests)
    $fatal(1,"TTU phase=%0d counters rays=%0d tests=%0d expected_tests=%0d",
       phase,rays_traced,triangles_tested,expected_tests);
   count=0;
   for(y=0;y<7;y=y+1)begin
    for(x=0;x<40;x=x+1)begin
      @(negedge clk);
      lookup_x=x*8+4;lookup_y=126+y*8+4;lookup_req=1;
      @(posedge clk);#1;
      if(lookup_hit !== ((phase==0)?golden0[y*40+x]:golden2[y*40+x]))
       $fatal(1,"TTU phase=%0d mismatch at tile (%0d,%0d) got=%b",phase,x,y,lookup_hit);
      if(lookup_hit)count=count+1;
    end
   end
   @(negedge clk);lookup_req=0;
   if(shadow_samples!=count)
    $fatal(1,"TTU hit count mismatch phase=%0d %0d != %0d",phase,shadow_samples,count);
   $display("PASS: beta2 TTU phase %0d, 280 real rays, %0d Moller triangles, %0d shadow tiles",phase,triangles_tested,count);
  end
 endtask
 initial begin
  $readmemh("beta2_vertices_phase0.hex",vertices0);
  $readmemh("beta2_vertices_phase2.hex",vertices2);
  $readmemh("beta2_shadow_phase0.hex",golden0);
  $readmemh("beta2_shadow_phase2.hex",golden2);
  repeat(6)@(negedge clk);rst_n=1;
  run_phase(0,3093);
  run_phase(2,3160);
  @(negedge clk);lookup_x=12;lookup_y=0;lookup_req=1;
  @(posedge clk);#1;
  if(lookup_hit!==0)$fatal(1,"TTU leaked shadow outside ground");
  $display("PASS: beta2 TTU 2-phase shadow oracle equivalence + ground clipping");
  $finish;
 end
endmodule
