`timescale 1ns/1ps
// Stage8 scene storage + conservative bounding-box tile binning.
// Rasterizes every tile, including empty tiles, for complete frame coverage.
// Clipped fan triangles are stored in an on-chip array (MAX_TRIANGLES).
// Single triangle stream, single tile at a time, backpressured throughout.
// No fixed screen-space triangle coordinates are assumed by the host.
module nova_v1_stage8_binner #(parameter MAX_TRIANGLES=64)(
 input wire clk,rst_n,
 input wire begin_valid,output wire begin_ready,input wire profile_standard,
 input wire cull_enable,store_material_ground,output wire tri_ground,
 input wire store_valid,output wire store_ready,input wire [423:0] store_triangle,
 input wire end_valid,output wire end_ready,
 output wire tile_valid,input wire tile_ready,
 output wire [5:0] tile_x,tile_y,
 output wire tri_valid,input wire tri_ready,output wire [423:0] tri_data,
 output wire finish_valid,input wire finish_ready,
 output wire done_valid,input wire done_ready,
 output reg overflow,output reg [15:0] triangles_stored,
 output reg [31:0] tiles_processed,triangles_emitted
);
 localparam IDLE=0,COLLECT=1,BEGIN=2,FETCH=3,SCAN=4,TRI=5,ENDT=6,DONE=7;
 localparam PRODUCTS=8, DECIDE=9, STORE=10, TEST_OVERLAP=11,
            PREP_TILE=12;
 reg [3:0] state;
 reg signed [13:0] dx1,dy1,dx2,dy2;
 reg signed [27:0] area_left,area_right;
 reg cull_q,ground_in,drop_triangle,overlap_q;
 reg [423:0] incoming;
 (* ramstyle = "M9K, no_rw_check" *) reg [423:0] triangles[0:MAX_TRIANGLES-1];
 reg [423:0] tri_q;
 reg [7:0] tile_x0,tile_x1,tile_x2,tile_y0,tile_y1,tile_y2;
 reg ground_q;
 reg ground_ram[0:MAX_TRIANGLES-1];
 reg profile;
 reg [5:0] tx,ty;
 reg [15:0] scan_idx;
 wire signed [13:0] dx10=$signed({2'b00,store_triangle[35:24]})-
                           $signed({2'b00,store_triangle[11:0]});
 wire signed [13:0] dy10=$signed({2'b00,store_triangle[47:36]})-
                           $signed({2'b00,store_triangle[23:12]});
 wire signed [13:0] dx20=$signed({2'b00,store_triangle[59:48]})-
                           $signed({2'b00,store_triangle[11:0]});
 wire signed [13:0] dy20=$signed({2'b00,store_triangle[71:60]})-
                           $signed({2'b00,store_triangle[23:12]});

 // Each 16x16 tile spans a fixed high-coordinate index. Bounding-box
 // overlap is EXACTLY equivalent to comparing the 8-bit tile indices of
 // all three vertices: min(x)>>4 <= tx <= max(x)>>4 (likewise for y).
 // Capture after the M9K read so no triangle RAM output traverses min3,
 // max3, four comparators and the state decision in a single cycle.
 wire [423:0] t=tri_q;
 wire overlaps=((tile_x0<={2'b0,tx})||(tile_x1<={2'b0,tx})||(tile_x2<={2'b0,tx})) &&
               ((tile_x0>={2'b0,tx})||(tile_x1>={2'b0,tx})||(tile_x2>={2'b0,tx})) &&
               ((tile_y0<={2'b0,ty})||(tile_y1<={2'b0,ty})||(tile_y2<={2'b0,ty})) &&
               ((tile_y0>={2'b0,ty})||(tile_y1>={2'b0,ty})||(tile_y2>={2'b0,ty}));
 wire [5:0] max_tx=profile?6'd39:6'd19;
 wire [5:0] max_ty=profile?6'd29:6'd11;
 assign begin_ready=rst_n&&state==IDLE;
 assign store_ready=rst_n&&state==COLLECT;
 assign end_ready=rst_n&&state==COLLECT&&!store_valid;
 assign tile_valid=rst_n&&state==BEGIN;
 assign tile_x=tx;assign tile_y=ty;
 assign tri_valid=rst_n&&state==TRI;
 assign tri_data=t;
 assign tri_ground=ground_q;
 assign finish_valid=rst_n&&state==ENDT;
 assign done_valid=rst_n&&state==DONE;
 localparam ADDR_BITS=$clog2(MAX_TRIANGLES);
 wire store_word=rst_n && state==STORE && !drop_triangle && triangles_stored<MAX_TRIANGLES;
 wire fetch_word=rst_n && state==FETCH && scan_idx<triangles_stored;
 always @(posedge clk)begin
  if(store_word)triangles[triangles_stored[ADDR_BITS-1:0]]<=incoming;
  if(fetch_word)tri_q<=triangles[scan_idx[ADDR_BITS-1:0]];
 end
 always @(posedge clk)begin
  if(!rst_n)begin
   state<=IDLE;profile<=0;tx<=0;ty<=0;scan_idx<=0;
   tile_x0<=0;tile_x1<=0;tile_x2<=0;tile_y0<=0;tile_y1<=0;tile_y2<=0;
   overflow<=0;triangles_stored<=0;tiles_processed<=0;triangles_emitted<=0;
  end else case(state)
   IDLE:if(begin_valid&&begin_ready)begin
     profile<=profile_standard;tx<=0;ty<=0;scan_idx<=0;overflow<=0;
     triangles_stored<=0;tiles_processed<=0;triangles_emitted<=0;state<=COLLECT;
   end
   COLLECT:begin
     if(store_valid&&store_ready)begin
       incoming<=store_triangle;ground_in<=store_material_ground;cull_q<=cull_enable;
       dx1<=dx10;dy1<=dy10;dx2<=dx20;dy2<=dy20;state<=PRODUCTS;
     end else if(end_valid&&end_ready)state<=BEGIN;
   end
   PRODUCTS:begin area_left<=dx1*dy2;area_right<=dy1*dx2;state<=DECIDE;end
   DECIDE:begin drop_triangle<=cull_q&&(area_left<=area_right);state<=STORE;end
   STORE:begin
     if(!drop_triangle)begin
       if(triangles_stored<MAX_TRIANGLES)begin
         ground_ram[triangles_stored]<=ground_in;
         triangles_stored<=triangles_stored+1'b1;
       end else overflow<=1;
     end
     state<=COLLECT;
   end
   BEGIN:if(tile_ready)begin scan_idx<=0;state<=FETCH;end
   // Explicit synchronous memory read allows inferred block RAM instead
   // of a wide asynchronous MAX_TRIANGLES-to-1 mux of 424-bit words.
   FETCH:begin
     if(scan_idx>=triangles_stored)state<=ENDT;
     else begin
                ground_q<=ground_ram[scan_idx];state<=PREP_TILE;end
   end
   PREP_TILE:begin
     tile_x0<=tri_q[11:4];tile_y0<=tri_q[23:16];
     tile_x1<=tri_q[35:28];tile_y1<=tri_q[47:40];
     tile_x2<=tri_q[59:52];tile_y2<=tri_q[71:64];
     state<=SCAN;
   end
   SCAN:begin overlap_q<=overlaps;state<=TEST_OVERLAP;end
   TEST_OVERLAP:begin
     if(overlap_q)state<=TRI;
     else begin scan_idx<=scan_idx+1'b1;state<=FETCH;end
   end
   TRI:if(tri_ready)begin
     triangles_emitted<=triangles_emitted+1'b1;
     scan_idx<=scan_idx+1'b1;state<=FETCH;
   end
   ENDT:if(finish_ready)begin
     tiles_processed<=tiles_processed+1'b1;
     if(tx==max_tx)begin
       tx<=0;
       if(ty==max_ty)state<=DONE;
       else begin ty<=ty+1'b1;state<=BEGIN;end
     end else begin tx<=tx+1'b1;state<=BEGIN;end
   end
   DONE:if(done_ready)state<=IDLE;
   default:state<=IDLE;
  endcase
 end
endmodule
