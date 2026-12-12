`timescale 1ns/1ps
// Isolate producer; execute real lane RAM, writer, palette, scan and pins.
// Decode coordinates ONLY from output HS/VS/DE, not the internal counters.
module tb_lane_video_rc;
 localparam N=307200, P=921600, HT=1650, F=1237500;
 reg clk=0,rst=0,hs=0,vs=0,de=0;
 reg [2:0] sw=0;
 wire hs_o,vs_o,de_o;wire [7:0] r,g,b;
 lane dut(.clk(clk),.reset_n(rst),.enable_in(sw),.vs_in(vs),.hs_in(hs),.de_in(de),
  .r_in(8'd0),.g_in(8'd0),.b_in(8'd0),.hs_out(hs_o),.vs_out(vs_o),.de_out(de_o),.r_out(r),.g_out(g),.b_out(b));
 always #6.734 clk=!clk;
 reg [3:0] pa[0:N-1],pb[0:N-1];reg [15:0] reps[0:15];
 reg [N-1:0] seen;
 reg wr=0;reg [9:0] wx=0;reg [8:0] wy=0;reg [15:0] rgb=0;
 integer t,h,v,ff,offset=203251,inv=0,diag=0,job=0,idx=0,oldswap=0,swaps=0,writes=0,fd=0,i;
 integer tick=0,last_h=-1,last_v=-1,hswidth=0,vswidth=0,dewidth=0;
 integer lines=-1,px=0,py=0,count=0,frames=0,cap=0;
 reg last_hs=0,last_vs=0,last_de=0,ready=0,diagnostic_expected=0;
 reg [23:0] ex,c;
 string prefix;
 function [23:0] palette(input [3:0] q);
  begin palette=(q==4'd1) ? 24'h2e555f : {{4{q[3:2]}},{8{q[1]}},{8{q[0]}}};end
 endfunction
 task dump_fb;
  integer k,bankbase,f;reg [3:0] q;reg [23:0] p;
  begin
   bankbase=dut.front ? 0 : N;
   f=$fopen($sformatf("../resultados/diagnostico_hdl/%s_fb_%0d.ppm",prefix,swaps+1),"wb");
   if(!f)$fatal(1,"FB dump open");$fwrite(f,"P6\n640 480\n255\n");
   for(k=0;k<N;k=k+1)begin
    q=(job==1) ? pb[k] : pa[k];
    if(dut.pixels[bankbase+k]!==q)$fatal(1,"FB mismatch (%0d,%0d) expected=%h actual=%h",k%640,k/640,q,dut.pixels[bankbase+k]);
    p=palette(q);$fwrite(f,"%c%c%c",p[23:16],p[15:8],p[7:0]);
   end
   $fclose(f);
  end
 endtask
 always @(posedge clk)if(dut.rst_n)begin
  if(dut.display_addr>=2*N||(dut.display_addr>=N)!=dut.front)$fatal(1,"read outside front");
  if(dut.we2)begin
   if(dut.address2>=2*N||(dut.address2>=N)==dut.front)$fatal(1,"write outside back");
   if(seen[dut.address2%N])$fatal(1,"duplicate write");
   seen[dut.address2%N]=1;writes=writes+1;
  end
  if(dut.present_boundary)diagnostic_expected=sw[0];
  if(dut.swap)begin
   if(!dut.present_boundary||dut.scan_de||dut.we0||dut.we1||dut.we2||wr||writes!=N||!(&seen))$fatal(1,"unsafe swap");
   dump_fb;swaps=swaps+1;writes=0;seen=0;
  end
 end
 always @(posedge clk)if(dut.rst_n)begin
  #1;tick=tick+1;
  if(hs_o)hswidth=hswidth+1;
  if(vs_o)vswidth=vswidth+1;
  if(de_o)dewidth=dewidth+1;
  if(!hs_o&&last_hs)begin if(hswidth!=40)$fatal(1,"HS width %0d",hswidth);hswidth=0;end
  if(!vs_o&&last_vs)begin if(vswidth!=8250)$fatal(1,"VS width %0d",vswidth);vswidth=0;end
  if(!de_o&&last_de)begin if(dewidth!=1280)$fatal(1,"DE width %0d",dewidth);dewidth=0;end
  if(vs_o&&!last_vs)begin
   if(last_v>=0&&(tick-last_v!=F||count!=P||cap!=0))$fatal(1,"VS period or incomplete frame");
   last_v=tick;lines=0;count=0;
  end
  if(hs_o&&!last_hs)begin
   if(last_h>=0&&tick-last_h!=HT)$fatal(1,"HS period");last_h=tick;
   if(lines>=0)lines=lines+1;
  end
  if(de_o&&lines>=0)begin
   if(!last_de)px=0;py=lines-25;
   if(px<0||px>=1280||py<0||py>=720)$fatal(1,"bad pin coordinates");
   ex=0;
   if(diagnostic_expected)ex={{8{(px[8]^py[8])}},{8{px[7]}},{8{py[7]}}};
   else if(swaps>0&&px>=160&&px<1120)begin
    i=(2*py/3)*640+2*(px-160)/3;
    ex=palette((swaps==2) ? pb[i] : pa[i]);
   end
   if({r,g,b}!==ex)$fatal(1,"first bad pin (%0d,%0d) expected=%h got=%h swap=%0d",px,py,ex,{r,g,b},swaps);
   if(px==0&&py==0&&swaps>0&&frames<5)begin
    cap=$fopen($sformatf("../resultados/diagnostico_hdl/%s_pins_%0d.ppm",prefix,frames+1),"wb");
    if(!cap)$fatal(1,"pin dump open");$fwrite(cap,"P6\n1280 720\n255\n");
   end
   if(cap)$fwrite(cap,"%c%c%c",r,g,b);
   count=count+1;px=px+1;
   if(px==1280&&py==719)begin
    if(count!=P)$fatal(1,"wrong active count");
    if(cap)begin $fclose(cap);cap=0;end
    frames=frames+1;$display("PIN PASS frame=%0d swap=%0d pixels=%0d first_bad=none",frames,swaps,count);
   end
  end
  last_hs=hs_o;last_vs=vs_o;last_de=de_o;
 end
 initial begin
  if($value$plusargs("OFFSET=%d",offset))begin end
  if($value$plusargs("INVERT=%d",inv))begin end
  diag=$test$plusargs("DIAG");prefix=$sformatf("rc_%0d_%0d_%0d",offset,inv,diag);
  $readmemh("../tests/pattern_0.hex",pa);$readmemh("../tests/pattern_1.hex",pb);$readmemh("../tests/palette_rgb565.hex",reps);
  seen=0;force dut.tile_write=wr;force dut.tile_x=wx;force dut.tile_y=wy;force dut.tile_rgb=rgb;
  force dut.exposure=3'd0;force dut.state=5'd9;
  repeat(5)@(negedge clk);rst=1;
  for(t=0;t<7*F;t=t+1)begin
   @(negedge clk);ff=(t+offset)/F;h=(t+offset)%HT;v=((t+offset)%F)/HT;
   de=(v<720&&h<1280&&ff!=4&&!(ff==3&&v==200));
   hs=(h>=1390&&h<1430)^inv;vs=(v>=725&&v<730)^inv;
   if(ff==4)begin hs=0;vs=0;end
   if(ff==3&&v==100&&h==1500)vs=1;
   if(diag)sw[0]=(t>2*F+1000&&t<4*F+1000);
   if(swaps!=oldswap)begin oldswap=swaps;job=job+1;idx=0;ready=0;force dut.state=5'd9;end
   wr=dut.rst_n&&job<3&&idx<N;
   if(wr)begin wx=idx%640;wy=idx/640;rgb=reps[(job==1) ? pb[idx] : pa[idx]];idx=idx+1;end
   if(job<3&&idx==N&&writes==N&&!dut.we0&&!dut.we1&&!dut.we2&&!ready)begin ready=1;force dut.state=5'd10;end
  end
  if(swaps!=3||frames<6)$fatal(1,"coverage swaps=%0d frames=%0d",swaps,frames);
  $display("PASS HDL autonomous 720p, framebuffer/pins, three atomic swaps, input loss, diagnostic switch");$finish;
 end
endmodule
