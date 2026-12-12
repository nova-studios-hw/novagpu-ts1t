`timescale 1ns/1ps
module tb_std_720p_bringup;
  reg pix_clk=0;
  always #5 pix_clk=~pix_clk;
  reg ext_rst_n=0;
  wire [7:0] vga_r,vga_g,vga_b;
  wire vga_hs,vga_vs,vga_de;
  integer i,high_hs,high_vs,active,total;
  nova_v1_std_720p_bringup dut(
    .pix_clk(pix_clk),.ext_rst_n(ext_rst_n),
    .vga_r(vga_r),.vga_g(vga_g),.vga_b(vga_b),
    .vga_hs(vga_hs),.vga_vs(vga_vs),.vga_de(vga_de)
  );
  initial begin
    repeat(8) @(negedge pix_clk);
    ext_rst_n=1;
    repeat(8) @(negedge pix_clk);
    if(dut.pix_rst_n!==1'b1) $fatal(1,"reset release missing");
    if($test$plusargs("FULL_TIMING")) begin
      // Align to physical frame start, then verify a whole 1650x750 period.
      wait(dut.timing.refreshes==32'd1);
      @(negedge pix_clk);
      high_hs=0;high_vs=0;active=0;total=0;
      for(i=0;i<1237500;i=i+1) begin
        @(negedge pix_clk);
        total=total+1;
        if(vga_hs)high_hs=high_hs+1;
        if(vga_vs)high_vs=high_vs+1;
        if(vga_de)active=active+1;
      end
      if(total!=1237500 || active!=921600 || high_hs!=30000 || high_vs!=8250)
        $fatal(1,"720p 60 timing counts total=%0d de=%0d hs=%0d vs=%0d",total,active,high_hs,high_vs);
      if(dut.timing.underflows!==0 || dut.timing.mismatches!==0)
        $fatal(1,"test pattern underflow/mismatch");
    end else begin
      repeat(4000) @(negedge pix_clk);
      if(dut.timing.underflows!==0 || dut.timing.mismatches!==0)
        $fatal(1,"test pattern underflow/mismatch");
    end
    $display("PASS physical parallel RGB 720p timing smoke test");
    $finish;
  end
endmodule
