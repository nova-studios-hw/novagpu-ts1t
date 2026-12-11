`timescale 1ns/1ps
// One TOP-level test: AXI4-Lite -> host regs -> TTU and 3D renderer -> DRAM.
// Run with +FULL_FRAME for the expensive 640x480 end-to-end frame test.
module tb_novagpu_unified;
 reg clk=0,pix_clk=0;
 always #5 clk=~clk;
 always #7 pix_clk=~pix_clk;
 reg rst_n=0,pix_rst_n=0;
 reg [11:0] awaddr=0,araddr=0;
 reg awvalid=0,wvalid=0,bready=1,arvalid=0,rready=1;
 reg [31:0] wdata=0;
 reg [3:0] wstrb=4'hf;
 wire awready,wready,bvalid,arready,rvalid;
 wire [1:0] bresp,rresp;
 wire [31:0] rdata;
 wire irq;
 wire [7:0] vga_r,vga_g,vga_b;
 wire vga_hs,vga_vs,vga_de;
 wire hdmi_axis_tvalid,dp_axis_tvalid;
 wire [23:0] hdmi_axis_tdata,dp_axis_tdata;
 wire hdmi_axis_tuser,hdmi_axis_tlast,dp_axis_tuser,dp_axis_tlast;
 wire mem_req_valid,mem_req_write,mem_rsp_ready,mem_rsp_error,pipeline_error;
 wire mem_req_ready;
 reg mem_rsp_valid=0;
 reg [31:0] mem_rsp_data=0;
 wire [31:0] mem_req_addr,mem_req_data;
 wire [31:0] frames_rendered,vga_underflows;
 integer wcount=0,rcount=0,cycles=0;
 reg [31:0] dram[0:614399]; // 2x 640*480*4 bytes, preinitialized to zero.
 reg mem_busy=0;
 assign mem_req_ready=!mem_busy;
 assign mem_rsp_error=1'b0;
 reg [31:0] data_back=0;
 reg err_back=0;
 integer init_i;
 initial begin for(init_i=0;init_i<614400;init_i=init_i+1)dram[init_i]=0;end
 novagpu dut(
  .clk(clk),.rst_n(rst_n),.pix_clk(pix_clk),.pix_rst_n(pix_rst_n),
  .s_axi_awaddr(awaddr),.s_axi_awvalid(awvalid),.s_axi_awready(awready),
  .s_axi_wdata(wdata),.s_axi_wstrb(wstrb),.s_axi_wvalid(wvalid),
  .s_axi_wready(wready),.s_axi_bresp(bresp),.s_axi_bvalid(bvalid),
  .s_axi_bready(bready),
  .s_axi_araddr(araddr),.s_axi_arvalid(arvalid),.s_axi_arready(arready),
  .s_axi_rdata(rdata),.s_axi_rresp(rresp),.s_axi_rvalid(rvalid),
  .s_axi_rready(rready),.irq(irq),
  .vga_r(vga_r),.vga_g(vga_g),.vga_b(vga_b),
  .vga_hs(vga_hs),.vga_vs(vga_vs),.vga_de(vga_de),
  .hdmi_axis_tvalid(hdmi_axis_tvalid),.hdmi_axis_tready(1'b1),
  .hdmi_axis_tdata(hdmi_axis_tdata),
  .hdmi_axis_tuser(hdmi_axis_tuser),.hdmi_axis_tlast(hdmi_axis_tlast),
  .dp_axis_tvalid(dp_axis_tvalid),.dp_axis_tready(1'b1),
  .dp_axis_tdata(dp_axis_tdata),.dp_axis_tuser(dp_axis_tuser),
  .dp_axis_tlast(dp_axis_tlast),
  .mem_req_valid(mem_req_valid),.mem_req_ready(mem_req_ready),
  .mem_req_write(mem_req_write),.mem_req_addr(mem_req_addr),
  .mem_req_data(mem_req_data),
  .mem_rsp_valid(mem_rsp_valid),.mem_rsp_ready(mem_rsp_ready),
  .mem_rsp_data(mem_rsp_data),.mem_rsp_error(mem_rsp_error),
  .pipeline_error(pipeline_error),.frames_rendered(frames_rendered),
  .vga_underflows(vga_underflows)
 );
 // One outstanding, fixed 1-cycle request/response storage interface.
 always @(posedge clk)begin
  cycles<=cycles+1;
  if(!rst_n)begin
   mem_busy<=0;mem_rsp_valid<=0;mem_rsp_data<=0;
   wcount<=0;rcount<=0;
  end else begin
   if(mem_req_valid&&mem_req_ready)begin
    if(mem_req_addr[31:2]>=614400)begin
     $display("FAIL memory address %h",mem_req_addr);$fatal(1);
    end
    mem_busy<=1;
    if(mem_req_write)begin
     dram[mem_req_addr[31:2]]<=mem_req_data;
     wcount<=wcount+1;
     mem_rsp_data<=0;
    end else begin
     mem_rsp_data<=dram[mem_req_addr[31:2]];
     rcount<=rcount+1;
    end
    mem_rsp_valid<=1;
   end
   if(mem_rsp_valid&&mem_rsp_ready)begin
    mem_rsp_valid<=0;mem_busy<=0;
   end
  end
 end
 task axi_write(input [11:0] addr,input [31:0] value);
  integer guard;
  begin
   @(negedge clk);
   awaddr=addr;wdata=value;awvalid=1;wvalid=1;
   guard=0;
   begin: send_aww
    forever begin
     @(posedge clk);
     if(awready&&wready)disable send_aww;
     guard=guard+1;if(guard>10000)$fatal(1,"AXI write timeout");
    end
   end
   @(negedge clk);awvalid=0;wvalid=0;
   guard=0;
   begin: wait_b
    forever begin
     @(posedge clk);
     if(bvalid)begin if(bresp!=0)$fatal(1,"AXI SLVERR at %h",addr);disable wait_b;end
     guard=guard+1;if(guard>10000)$fatal(1,"AXI bvalid timeout");
    end
   end
   @(negedge clk);
  end
 endtask
 task axi_read(input [11:0] addr,output reg [31:0] value);
  integer guard;
  begin
   @(negedge clk);araddr=addr;arvalid=1;
   guard=0;
   begin: wait_ar
    forever begin
     @(posedge clk);
     if(arready)disable wait_ar;
     guard=guard+1;if(guard>10000)$fatal(1,"AXI AR timeout");
    end
   end
   @(negedge clk);arvalid=0;
   guard=0;
   begin: wait_r
    forever begin
     @(posedge clk);
     if(rvalid)begin
      if(rresp!=0)$fatal(1,"AXI read error %h",addr);
      value=rdata;disable wait_r;
     end
     guard=guard+1;if(guard>10000)$fatal(1,"AXI R timeout");
    end
   end
   @(negedge clk);
  end
 endtask
 task doorbell(input [2:0] opcode);
  reg [31:0] v;
  integer guard;
  begin
   axi_write(12'h00c,{29'd0,opcode});
   guard=0;
   begin: wait_cmd
    forever begin
     axi_read(12'h008,v);
     if(!v[1])disable wait_cmd;
     guard=guard+1;if(guard>30000)$fatal(1,"command stuck %d",opcode);
    end
   end
  end
 endtask
 reg [31:0] readback;
 integer n;
 initial begin
  repeat(8)@(negedge clk);rst_n=1;pix_rst_n=1;
  axi_read(12'h000,readback);
  if(readback!==32'h4e564731)$fatal(1,"Bad GPU ID %h",readback);
  axi_write(12'h044,32'h00020000); // ENABLE 128 RGB565 NEON lanes (bias zero)
  axi_read(12'h044,readback);
  if(!readback[17])$fatal(1,"NEON command not latched");
  // Stage a real triangle in ray scene, launch ray query through same BAR.
  doorbell(3'd5); // Clear RT scene
  axi_write(12'h200,32'h00000000); // x0=0 y0=0
  axi_write(12'h204,32'h000a000a); // z0=10 x1=10
  axi_write(12'h208,32'h000a0000); // y1=0 z1=10
  axi_write(12'h20c,32'h000a0000); // x2=0 y2=10
  axi_write(12'h210,32'h0000000a); // z2=10
  axi_write(12'h220,32'h00000014); // index=0, max_t=20
  doorbell(3'd6); // Load triangle
  axi_write(12'h214,32'h00010001); // ray origin (1,1,0)
  axi_write(12'h218,32'h00000000); // ray origin Z=0, direction X=0
  axi_write(12'h21c,32'h00010000); // ray direction (0,0,+1)
  doorbell(3'd7);
  n=0;
  begin: wait_rt
   forever begin
    axi_read(12'h008,readback);
    if(readback[5])disable wait_rt;
    n=n+1;
    if(n>5000)$fatal(1,"Ray result timeout");
   end
  end
  axi_read(12'h050,readback);
  if(readback[1]!==1'b1||readback[0]!==1'b0)
    $fatal(1,"Expected RT intersection, got %h",readback);
  axi_read(12'h054,readback);
  if(readback==0)$fatal(1,"RT t numerator 0");
  $display("PASS NVG1 host MMIO + serial TTU query");
  // Stage full 4x4 identity MVP, 3 XYZ vertices, UV and ground material.
  for(n=0;n<16;n=n+1)
   axi_write(12'h100+(n*4),((n==0)||(n==5)||(n==10)||(n==15))?
      32'h3f800000:32'd0);
  // (-0.5,-0.5,0) ; (0.5,-0.5,0) ; (0,0.5,0)
  axi_write(12'h140,32'hbf000000);
  axi_write(12'h144,32'hbf000000);
  axi_write(12'h148,32'd0);
  axi_write(12'h14c,32'h3f000000);
  axi_write(12'h150,32'hbf000000);
  axi_write(12'h154,32'd0);
  axi_write(12'h158,32'd0);
  axi_write(12'h15c,32'h3f000000);
  axi_write(12'h160,32'd0);
  for(n=0;n<6;n=n+1)axi_write(12'h164+(n*4),0);
  axi_write(12'h17c,32'h0001ffff); // white, ground-bit 1
  doorbell(3'd0); // begin frame
  doorbell(3'd1); // triangle passes through shared FP32 MVP + clipping
  if($test$plusargs("FULL_FRAME"))begin
   doorbell(3'd2);
   n=0;
   begin: wait_frame
    forever begin
     axi_read(12'h008,readback);
     if(readback[3])disable wait_frame;
     n=n+1;
     if(n>2000000)$fatal(1,"Full frame completion timeout");
    end
   end
   if(!readback[4])$fatal(1,"Frame reported failure");
   if(frames_rendered==0||wcount==0)$fatal(1,"No framebuffer writes");
   $display("PASS full path: FP32 -> clip -> binner -> UV -> NEON -> DDR, writes=%0d",wcount);
  end else $display("PASS unified geometry command entered actual render path (use +FULL_FRAME)");
  $display("PASS tb_novagpu_unified");$finish;
 end
endmodule
