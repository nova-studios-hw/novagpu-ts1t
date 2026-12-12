`timescale 1ns/1ps
module tb_stage14s_video_timing_differential;
  reg clk=0;
  always #5 clk=~clk;
  reg rst_n=0, enabled=1, timing_720p=1, s_valid=1;
  reg [10:0] s_x=0;
  reg [9:0] s_y=0;
  reg [15:0] s_rgb565=16'h55aa;
  wire [7:0] nr,ng,nb,rr,rg,rb;
  wire nh,nv,nd, rh,rv,rd;
  wire nsready,rsready;
  wire [10:0] nx,rx;
  wire [9:0] ny,ry;
  wire [31:0] nu,nm,nf,ru,rm,rf;
  reg [31:0] rand_state=32'hc0ffeecd;
  integer cycle;
  nova_v1_video_timing dut(
    .clk(clk),.rst_n(rst_n),.timing_720p(timing_720p),.enabled(enabled),
    .s_valid(s_valid),.s_ready(nsready),.s_x(s_x),.s_y(s_y),.s_rgb565(s_rgb565),
    .vga_r(nr),.vga_g(ng),.vga_b(nb),.vga_hs(nh),.vga_vs(nv),.vga_de(nd),
    .active_x(nx),.active_y(ny),.underflows(nu),.mismatches(nm),.refreshes(nf)
  );
  nova_v1_stage14r_video_timing_ref reference_dut(
    .clk(clk),.rst_n(rst_n),.timing_720p(timing_720p),.enabled(enabled),
    .s_valid(s_valid),.s_ready(rsready),.s_x(s_x),.s_y(s_y),.s_rgb565(s_rgb565),
    .vga_r(rr),.vga_g(rg),.vga_b(rb),.vga_hs(rh),.vga_vs(rv),.vga_de(rd),
    .active_x(rx),.active_y(ry),.underflows(ru),.mismatches(rm),.refreshes(rf)
  );
  initial begin
    repeat(4) @(negedge clk);
    rst_n=1;
    for(cycle=0;cycle<25000;cycle=cycle+1) begin
      @(negedge clk);
      if ({nr,ng,nb,nh,nv,nd,nx,ny,nsready} !==
          {rr,rg,rb,rh,rv,rd,rx,ry,rsready})
        $fatal(1,"Stage14S output changed cycle=%0d",cycle);
      if ((nu+dut.underflow_pending)!==ru ||
          (nm+dut.mismatch_pending)!==rm || nf!==rf)
        $fatal(1,"Stage14S counter mismatch cycle=%0d new=%0d ref=%0d",cycle,nu,ru);
      rand_state = {rand_state[30:0],rand_state[31]^rand_state[21]^rand_state[1]^rand_state[0]};
      enabled = cycle%97 != 0;
      s_valid = rand_state[0] | rand_state[3];
      s_x = rand_state[5] ? nx : (rand_state[17:7]);
      s_y = rand_state[6] ? ny : (rand_state[18:9]);
      s_rgb565 = rand_state[15:0];
    end
    $display("PASS Stage14S video pixel/sync exact, diagnostics delayed 1 cycle");
    $finish;
  end
endmodule
