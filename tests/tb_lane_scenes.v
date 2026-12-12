`timescale 1ns/1ps
// Unforced end-to-end lane. Replay exact sampled JPG bits on all 720p rows,
// compare 3+ presentations of A, reject corrupted A, publish different B.
// +ROM runs the rotating ROM, no host packet. Save actual RTL FB and pins.
module tb_lane_scenes;
 localparam N=307200,F=1237500;
 reg clk=0,rst=0,de=0,hs=0,vs=0;reg [7:0] red=0;
 wire de_o,hs_o,vs_o;wire [7:0] r,g,b;
 lane dut(.clk(clk),.reset_n(rst),.enable_in(3'd0),.vs_in(vs),.hs_in(hs),.de_in(de),
 .r_in(red),.g_in(red),.b_in(red),.de_out(de_o),.hs_out(hs_o),.vs_out(vs_o),.r_out(r),.g_out(g),.b_out(b));
 always #6.734 clk=!clk;
 reg [511:0] a[0:23],bad[0:23],alt[0:23];
 reg ground_interior[0:N-1];
 reg [3:0] first_a[0:N-1],front_copy[0:N-1];
 reg [15:0] first_z[0:N-1],depth_back[0:N-1];
 reg [N-1:0] seen;
 integer rom=0,t,h,v,ff,nframes,swaps=0,writes=0,drains=0,id=0,old_id=0;
 integer n_a=0,n_b=0,n_rom=0,accepts=0,rejects=0,busy_accepts=0;
 integer pin_frames=0,lines=-1,px=0,py=0,pin_count=0,pf=0,expected_id=0;
 integer i,k,xx,yy,off,fd,diff,holes,changed_geometry;
 reg last_vs=0,last_hs=0,last_de=0;reg [23:0] expect_rgb,c;
 reg [31:0] hash,last_hash;reg [7:0] last_angle;
 reg [31:0] first_a_hash;reg [31:0] first_a_depth;
 string prefix;
 function [23:0] pal(input [3:0] q);begin pal=q==1?24'h2e555f:{{4{q[3:2]}},{8{q[1]}},{8{q[0]}}};end endfunction
 always @(posedge clk)if(dut.rst_n)begin
  if(dut.state==dut.FAULT)$fatal(1,"renderer fault");
  if(dut.host_link.accepted)begin accepts=accepts+1;if(dut.state!=dut.PRESENT&&dut.state!=dut.POSE)busy_accepts=busy_accepts+1;end
  if(dut.host_link.rejected)rejects=rejects+1;
  if(dut.state==dut.TRIANGLE&&dut.tri_ok&&dut.tri_num==0)begin
   id=0;
   if(dut.scene_active)begin
    if(dut.submitted_geometry===a[1][287:0])id=1;
    else if(dut.submitted_geometry===alt[1][287:0])id=2;
    else $fatal(1,"unexpected/corrupt host geometry");
    if(dut.scene_matrix!==(id==1?a[0]:alt[0]))$fatal(1,"mixed matrix");
   end
  end
  if(dut.tile_write)begin
   k=dut.tile_y*640+dut.tile_x;
   if(k<0||k>=N||seen[k])$fatal(1,"invalid/duplicate raster export");
   seen[k]=1;writes=writes+1;depth_back[k]=dut.core.pz;
  end
  if(dut.we2)begin
   if(dut.address2>=2*N||(dut.address2>=N)==dut.front)$fatal(1,"front-bank overwrite");
   drains=drains+1;
  end
  if(dut.swap)begin
   if(dut.scan_de||dut.we0||dut.we1||dut.we2||dut.tile_write||writes!=N||drains!=N||!(&seen))$fatal(1,"illegal publish");
   if(id==0&&n_a>0)$fatal(1,"returned to ROM after host activation");
   if(old_id==2&&id!=2)$fatal(1,"scene B replaced unexpectedly");
   if(id==2&&rejects==0)$fatal(1,"corrupt packet not tested before B");
   off=dut.front?0:N;diff=0;holes=0;changed_geometry=0;hash=32'h811c9dc5;
   fd=$fopen($sformatf("../resultados/diagnostico_hdl/%s_fb_%0d.ppm",prefix,swaps+1),"wb");
   if(!fd)$fatal(1,"cannot open FB dump");$fwrite(fd,"P6\n640 480\n255\n");
   for(i=0;i<N;i=i+1)begin
    xx=i%640;yy=i/640;front_copy[i]=dut.pixels[off+i];
    if((^front_copy[i])===1'bx||(^depth_back[i])===1'bx)$fatal(1,"uninitialized framebuffer/Z");
    hash=(hash^{28'd0,front_copy[i]})*32'h01000193;
    c=pal(front_copy[i]);$fwrite(fd,"%c%c%c",c[23:16],c[15:8],c[7:0]);
    if(id==1)begin
     if(ground_interior[i]&&(depth_back[i]==16'hffff||front_copy[i]==0))holes=holes+1;
     if(n_a==0)begin first_a[i]=front_copy[i];first_z[i]=depth_back[i];end
     else begin
      if(first_z[i]!==depth_back[i])$fatal(1,"host depth changed x=%d y=%d",xx,yy);
      if(first_a[i]!==front_copy[i])begin
       diff=diff+1;
        $fatal(1,"static A RGB changed x=%d y=%d",xx,yy);
      end
     end
    end
    if(id==2&&first_z[i]!==depth_back[i])changed_geometry=changed_geometry+1;
   end
   $fclose(fd);
   if(id==1)begin if(holes!=0)$fatal(1,"ground holes away from geometry edges: %d",holes);n_a=n_a+1;if(n_a==1)first_a_hash=hash;end
   if(id==2)begin if(hash==first_a_hash||changed_geometry<100)$fatal(1,"B not distinct");n_b=n_b+1;end
   if(id==0)begin
    if(rom&&n_rom>0&&(dut.angle!=last_angle+8'd1||hash==last_hash))$fatal(1,"ROM pose did not advance");
    last_angle=dut.angle;last_hash=hash;n_rom=n_rom+1;
   end
   $display("PRESENT id=%d angle=%d cycles=%d diff_static_A=%d ground_holes=%d hash=%h",id,dut.angle,dut.last_render_cycles,diff,holes,hash);
   expected_id=id;old_id=id;swaps=swaps+1;writes=0;drains=0;seen=0;
  end
 end
 // For each pin frame decode position using pin HS, VS and DE only. Compare
 // ALL pixels, including the bars, against the captured front bank. No HUD is
 // generated until 60 VS edges, and this test finishes earlier.
 always @(posedge clk)if(dut.rst_n)begin
  #1;
  if(vs_o&&!last_vs)begin
   if(pf!=0)$fatal(1,"partial visible frame");
   lines=0;pin_count=0;
  end
  if(hs_o&&!last_hs&&lines>=0)lines=lines+1;
  if(!de_o||!last_de)px=0;
  if(de_o&&lines>=25&&lines<745&&swaps>0)begin
   py=lines-25;
   if(px==0&&py==0)begin
    pf=$fopen($sformatf("../resultados/diagnostico_hdl/%s_pins_%0d.ppm",prefix,pin_frames+1),"wb");
    if(!pf)$fatal(1,"cannot open pin dump");$fwrite(pf,"P6\n1280 720\n255\n");
   end
   if(px>=1280||pf==0)$fatal(1,"missing/extra pin line");
   expect_rgb=0;if(px>=160&&px<1120)expect_rgb=pal(front_copy[(2*py/3)*640+2*(px-160)/3]);
   if({r,g,b}!==expect_rgb)$fatal(1,"first bad pin x=%d y=%d expected=%h got=%h",px,py,expect_rgb,{r,g,b});
   $fwrite(pf,"%c%c%c",r,g,b);pin_count=pin_count+1;
   if(px==1279&&py==719)begin
    if(pin_count!=921600)$fatal(1,"partial pin image");$fclose(pf);pf=0;pin_frames=pin_frames+1;
    $display("PIN PASS scene=%d 921600 pixels",expected_id);
   end
   px=px+1;
  end
  last_vs=vs_o;last_hs=hs_o;last_de=de_o;
 end
 initial begin
  rom=$test$plusargs("ROM");prefix=rom?"rom":"host";nframes=rom ? 7 : 15;seen=0;
  $readmemh("../tests/scene_jpg.hex",a);$readmemh("../tests/scene_bad.hex",bad);$readmemh("../tests/scene_b.hex",alt);
  $readmemh("../tests/ground_A_interior.hex",ground_interior);
  for(t=0;t<nframes*F;t=t+1)begin
   @(negedge clk);ff=t/F;h=(t%F)%1650;v=(t%F)/1650;rst=t>=500;
   de=(v<720&&h<1280);hs=(h>=1390&&h<1430);vs=(v>=725&&v<730);red=0;
   if(!rom&&v<96&&h<1024)begin
    if(ff<7)red={8{a[v/4][511-h/2]}};
    else if(ff<10)red={8{bad[v/4][511-h/2]}};
    else red={8{alt[v/4][511-h/2]}};
   end
  end
  if(rom)begin if(n_rom<3||accepts!=0||pin_frames<3)$fatal(1,"ROM coverage");$display("PASS ROM rotates; pins match fixed scale");end
  else begin
   if(n_a<3||n_b<2||rejects<1||busy_accepts<2||pin_frames<6)$fatal(1,"coverage A=%d B=%d rejects=%d busy=%d pins=%d",n_a,n_b,rejects,busy_accepts,pin_frames);
   $display("PASS repeated JPG, static RGB/depth, ground interior, CRC rejection and distinct B; accepts=%d rejects=%d",accepts,rejects);
  end
  $finish;
 end
endmodule
