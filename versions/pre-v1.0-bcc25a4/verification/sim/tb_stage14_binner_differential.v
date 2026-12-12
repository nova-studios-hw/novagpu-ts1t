`timescale 1ns/1ps
// Stage14: compare FULL ordered stream of triangles and tiles against exact
// 13R1 Multimodelo golden binner, allowing different internal latencies.
module tb_stage14_binner_differential;
 reg clk=0; always #5 clk=~clk;
 reg rst_n=0,begin_valid=0,profile_standard=0,cull_enable=0;
 reg store_material_ground=0,store_valid=0,end_valid=0;
 reg [423:0] store_triangle=0;
 wire ob,nb,os,ns,oe,ne,ot,nt,otr,ntr,of,nf,od,nd;
 wire [5:0] ox,oy,nx,ny;
 wire [423:0] old_data,new_data;
 wire old_ground,new_ground;
 wire old_overflow,new_overflow;
 wire [15:0] os_count,ns_count;
 wire [31:0] old_tiles,new_tiles,old_emitted,new_emitted;
 reg [423:0] old_trace[0:1023],new_trace[0:1023];
 reg [12:0] old_tag[0:1023],new_tag[0:1023];
 reg [11:0] old_tile[0:1023],new_tile[0:1023];
 integer old_n=0,new_n=0,old_tn=0,new_tn=0, i;
 nova_v1_stage8_binner_ref14 #(.MAX_TRIANGLES(4)) old_b(
 .clk(clk),.rst_n(rst_n),.begin_valid(begin_valid),.begin_ready(ob),
 .profile_standard(profile_standard),.cull_enable(cull_enable),
 .store_material_ground(store_material_ground),.tri_ground(old_ground),
 .store_valid(store_valid),.store_ready(os),.store_triangle(store_triangle),
 .end_valid(end_valid),.end_ready(oe),.tile_valid(ot),.tile_ready(1'b1),
 .tile_x(ox),.tile_y(oy),.tri_valid(otr),.tri_ready(1'b1),
 .tri_data(old_data),.finish_valid(of),.finish_ready(1'b1),
 .done_valid(od),.done_ready(1'b0),.overflow(old_overflow),
 .triangles_stored(os_count),.tiles_processed(old_tiles),
 .triangles_emitted(old_emitted));
 nova_v1_stage8_binner #(.MAX_TRIANGLES(4)) new_b(
 .clk(clk),.rst_n(rst_n),.begin_valid(begin_valid),.begin_ready(nb),
 .profile_standard(profile_standard),.cull_enable(cull_enable),
 .store_material_ground(store_material_ground),.tri_ground(new_ground),
 .store_valid(store_valid),.store_ready(ns),.store_triangle(store_triangle),
 .end_valid(end_valid),.end_ready(ne),.tile_valid(nt),.tile_ready(1'b1),
 .tile_x(nx),.tile_y(ny),.tri_valid(ntr),.tri_ready(1'b1),
 .tri_data(new_data),.finish_valid(nf),.finish_ready(1'b1),
 .done_valid(nd),.done_ready(1'b0),.overflow(new_overflow),
 .triangles_stored(ns_count),.tiles_processed(new_tiles),
 .triangles_emitted(new_emitted));
 always @(posedge clk)begin
  if(rst_n)begin
   if(ot)begin old_tile[old_tn]={ox,oy};old_tn=old_tn+1;end
   if(nt)begin new_tile[new_tn]={nx,ny};new_tn=new_tn+1;end
   if(otr)begin old_trace[old_n]=old_data;old_tag[old_n]={ox,oy,old_ground};old_n=old_n+1;end
   if(ntr)begin new_trace[new_n]=new_data;new_tag[new_n]={nx,ny,new_ground};new_n=new_n+1;end
  end
 end
 task send_tri;
  input [11:0] x0,y0,x1,y1,x2,y2;
  input ground;
  reg [423:0] payload;
  begin
   payload=424'h00123456abcdef9876543210f001;
   payload[11:0]=x0;payload[23:12]=y0;
   payload[35:24]=x1;payload[47:36]=y1;
   payload[59:48]=x2;payload[71:60]=y2;
   @(negedge clk);while(!(os&&ns))@(negedge clk);
   store_triangle=payload;store_material_ground=ground;store_valid=1;
   @(negedge clk);store_valid=0;
  end
 endtask
 initial begin
  repeat(4)@(negedge clk);rst_n=1;
  @(negedge clk);if(!(ob&&nb))$fatal(1,"begin_ready mismatch");begin_valid=1;
  @(negedge clk);begin_valid=0;
  send_tri(12'd10,12'd10,12'd28,12'd11,12'd17,12'd27,1'b1);
  send_tri(12'd15,12'd15,12'd16,12'd16,12'd15,12'd16,1'b0);
  send_tri(12'd600,12'd400,12'd610,12'd420,12'd630,12'd440,1'b1);
  @(negedge clk);while(!(oe&&ne))@(negedge clk);end_valid=1;
  @(negedge clk);end_valid=0;
  wait(od&&nd);#1;
  if(old_n!=new_n||old_tn!=new_tn)$fatal(1,"stream sizes old_n=%0d new_n=%0d old_tiles=%0d new_tiles=%0d",old_n,new_n,old_tn,new_tn);
  for(i=0;i<old_n;i=i+1)if(old_trace[i]!==new_trace[i]||old_tag[i]!==new_tag[i])
    $fatal(1,"triangle mismatch at %0d",i);
  for(i=0;i<old_tn;i=i+1)if(old_tile[i]!==new_tile[i])
    $fatal(1,"tile mismatch at %0d",i);
  if(old_emitted!==new_emitted||old_tiles!==new_tiles||os_count!==ns_count||old_overflow!==new_overflow)
    $fatal(1,"counter mismatch");
  $display("PASS stage14 binner differential: tiles=%0d triangles=%0d",old_tn,old_n);
  $finish;
 end
 initial begin #5000000;$fatal(1,"TIMEOUT binner diff");end
endmodule
