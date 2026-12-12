`timescale 1ns/1ps
// Compile twice: -Ptb_stage14_scaler_differential.PROFILE=0 and =1.
// Verify data, valid/ready, and horizontal/vertical repeat under stalls.
module tb_stage14_scaler_differential;
 parameter PROFILE=0;
 localparam WIDTH=PROFILE?640:320;
 localparam EXPECTED=PROFILE?2560:5120;
 reg clk=0;always #5 clk=~clk;
 reg rst_n=0,enabled=1,s_valid=0,s_last=0;
 reg [10:0] s_x=0;reg [9:0] s_y=0;
 reg [15:0] s_rgb565=0;
 wire ory,nry,ov,nv;
 reg m_ready=0;
 wire [10:0] ox,nx;wire [9:0] oy,ny;
 wire [15:0] oc,nc;wire ol,nl,ob,nb;
 wire [31:0] oerr,nerr,ofr,nfr;
 integer cycle=0,count=0,i;
 nova_v1_stage10_scan_scaler_ref14 old_s(
  .clk(clk),.rst_n(rst_n),.enabled(enabled),.profile_standard(PROFILE!=0),
  .s_valid(s_valid),.s_ready(ory),.s_x(s_x),.s_y(s_y),
  .s_rgb565(s_rgb565),.s_last(s_last),
  .m_valid(ov),.m_ready(m_ready),.m_x(ox),.m_y(oy),
  .m_rgb565(oc),.m_last(ol),.busy(ob),.input_errors(oerr),.frames_scaled(ofr));
 nova_v1_stage10_scan_scaler new_s(
  .clk(clk),.rst_n(rst_n),.enabled(enabled),.profile_standard(PROFILE!=0),
  .s_valid(s_valid),.s_ready(nry),.s_x(s_x),.s_y(s_y),
  .s_rgb565(s_rgb565),.s_last(s_last),
  .m_valid(nv),.m_ready(m_ready),.m_x(nx),.m_y(ny),
  .m_rgb565(nc),.m_last(nl),.busy(nb),.input_errors(nerr),.frames_scaled(nfr));
 always @(negedge clk)begin
  cycle=cycle+1;
  m_ready=(cycle%11)!=3 && (cycle%11)!=7;
 end
 always @(posedge clk) if(rst_n)begin
  if(ory!==nry||ov!==nv||ob!==nb)$fatal(1,"ready/valid/busy mismatch at %0d",cycle);
  if(ov)begin
   if({ox,oy,oc,ol}!=={nx,ny,nc,nl})$fatal(1,"pixel mismatch at %0d",count);
   if(m_ready)count=count+1;
  end
  if(oerr!==nerr||ofr!==nfr)$fatal(1,"counter mismatch");
 end
 initial begin
  repeat(5)@(negedge clk);rst_n=1;
  for(i=0;i<WIDTH;i=i+1)begin
   @(negedge clk);
   wait(ory&&nry);
   s_valid=1;s_x=i;s_y=0;s_rgb565=((i*16'h137)^16'hd221);
   s_last=(i==WIDTH-1);
   @(negedge clk);s_valid=0;
  end
  wait(count>=EXPECTED);#1;
  if(oerr!==0||nerr!==0)$fatal(1,"input errors %0d %0d",oerr,nerr);
  $display("PASS stage14 scaler PROFILE=%0d output beats=%0d",PROFILE,count);
  $finish;
 end
 initial begin #10000000;$fatal(1,"TIMEOUT scaler diff");end
endmodule
