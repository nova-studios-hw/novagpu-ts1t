`timescale 1ns/1ps
// Compare all ordered reciprocal transactions from Stage12 and Stage13.
// Different pipeline latencies and independent output stalls are allowed.
module tb_stage14r_recip_differential;
 reg clk=0;always #5 clk=~clk;
 reg rst_n=0;
 integer cycles=0,send_old=0,send_new=0,got_old=0,got_new=0,i;
 localparam N=256;
 reg [63:0] vectors[0:N-1];
 wire iv_o=(send_old<N),iv_n=(send_new<N);
 wire [63:0] d_o=vectors[(send_old<N)?send_old:N-1];
 wire [63:0] d_n=vectors[(send_new<N)?send_new:N-1];
 wire ir_o,ir_n,ov_o,ov_n,zero_o,zero_n;
 wire [31:0] rec_o,rec_n,side_o,side_n;
 wire [6:0] msb_o,msb_n;
 wire ready_o=(cycles%7!=3),ready_n=(cycles%5!=2);
 reg [71:0] outputs_o[0:N-1],outputs_n[0:N-1];
 nova_v1_stage10_recip_pipe_ref_stage14 #(.SIDE_W(32)) dut_old(
  .clk(clk),.rst_n(rst_n),.in_valid(iv_o),.in_ready(ir_o),
  .in_denominator(d_o),.in_side(send_old),
  .out_valid(ov_o),.out_ready(ready_o),
  .out_recip_q30(rec_o),.out_den_msb(msb_o),
  .out_zero(zero_o),.out_side(side_o));
 nova_v1_stage10_recip_pipe #(.SIDE_W(32)) dut_new(
  .clk(clk),.rst_n(rst_n),.in_valid(iv_n),.in_ready(ir_n),
  .in_denominator(d_n),.in_side(send_new),
  .out_valid(ov_n),.out_ready(ready_n),
  .out_recip_q30(rec_n),.out_den_msb(msb_n),
  .out_zero(zero_n),.out_side(side_n));
 always @(posedge clk)if(rst_n)begin
  cycles<=cycles+1;
  if(iv_o&&ir_o)send_old<=send_old+1;
  if(iv_n&&ir_n)send_new<=send_new+1;
  if(ov_o&&ready_o)begin
   if(got_old>=N)$fatal(1,"reference overrun");
   outputs_o[got_old]<={zero_o,msb_o,rec_o,side_o};got_old<=got_old+1;
  end
  if(ov_n&&ready_n)begin
   if(got_new>=N)$fatal(1,"new overrun");
   outputs_n[got_new]<={zero_n,msb_n,rec_n,side_n};got_new<=got_new+1;
  end
  if(got_old==N&&got_new==N)begin
   for(i=0;i<N;i=i+1)if(outputs_o[i]!==outputs_n[i])
    $fatal(1,"reciprocal mismatch at %0d: %h vs %h",i,outputs_o[i],outputs_n[i]);
   $display("PASS Stage14R reciprocal differential 256 transactions, independent stalls");
   $finish;
  end
  if(cycles>5000)$fatal(1,"watchdog old=%0d new=%0d",got_old,got_new);
 end
 integer j;
 initial begin
  vectors[0]=0;vectors[1]=1;vectors[2]=2;
  vectors[3]=64'hffffffffffffffff;
  vectors[4]=64'h8000000000000000;
  vectors[5]=64'h0000000080000000;
  vectors[6]=64'h0000000100000000;
  for(j=7;j<N;j=j+1)begin
   vectors[j]={32'h9e3779b9 ^ (j*32'd12213),32'h5b6d1f29+(j*32'd27119)};
  end
  repeat(6)@(negedge clk);rst_n=1;
 end
endmodule
