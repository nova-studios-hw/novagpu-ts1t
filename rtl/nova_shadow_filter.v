`timescale 1ns/1ps
// One reconstructed visibility decision per internal pixel of the receiver.
// The ray centers are 8 pixels apart horizontally and 4 vertically.
module nova_shadow_filter(input wire clk,rst_n,run,output reg done,
 input wire wr,input wire [9:0] wr_addr,input wire [3:0] alpha,
 input wire [10:0] x,input wire [9:0] y, output wire hit);

 reg fine[0:32767];
 reg [14:0] address;
 reg issued_last;
 wire [5:0] cx=address[8:3];
 wire [3:0] cy=address[14:11];
 wire [5:0] nx=(cx==63)?cx:cx+1'b1;
 wire [3:0] ny=(cy==15)?cy:cy+1'b1;
 wire [3:0] a,b,c,d;
 // Four synchronous read addresses require independent read ports.
 nova_alpha_ram r00(clk,wr,wr_addr,alpha,{cy,cx},a);
 nova_alpha_ram r01(clk,wr,wr_addr,alpha,{cy,nx},b);
 nova_alpha_ram r10(clk,wr,wr_addr,alpha,{ny,cx},c);
 nova_alpha_ram r11(clk,wr,wr_addr,alpha,{ny,nx},d);
 reg [2:0] fx;
 reg [1:0] fy0,fy1;
 reg [7:0] upper,lower;
 reg [9:0] weight;
 reg [14:0] addr0,addr1,addr2;
 reg valid0,valid1,valid2;
 // 4x4 ordered threshold centered in each interval.
 wire [3:0] rank={addr2[0]^addr2[9],addr2[9],addr2[1]^addr2[10],addr2[10]};
 wire [9:0] threshold={1'b0,rank,5'b10000};
 reg visible,read_bit;
 wire [5:0] ry=y[5:0]-6'd24;
 wire [8:0] rx=x[8:0]-9'd64;
 assign hit=visible && read_bit;
 always @(posedge clk)begin
  read_bit<=fine[{ry,rx}];
  visible<=x>=64 && x<576 && y>=280 && y<344;
  if(!rst_n || !run)begin address<=0;issued_last<=0;done<=0;valid0<=0;valid1<=0;valid2<=0;end
  else begin
   valid0<=!issued_last;valid1<=valid0;valid2<=valid1;
   if(!issued_last)begin
    fx<=address[2:0];fy0<=address[10:9];addr0<=address;
    address<=address+1'b1;if(&address)issued_last<=1;
   end
   addr1<=addr0;fy1<=fy0;
   upper<=a*(4'd8-fx)+b*fx;
   lower<=c*(4'd8-fx)+d*fx;
   weight<=upper*(3'd4-fy1)+lower*fy1;
   addr2<=addr1;
   if(valid2)begin
    fine[addr2]<=weight>=threshold || weight==480;
    if(&addr2)done<=1;
   end
  end
 end
endmodule

module nova_alpha_ram(input wire clk,write_en,input wire [9:0] write_addr,
 input wire [3:0] data,input wire [9:0] read_addr,output reg [3:0] q);
 (* ramstyle = "M9K, no_rw_check" *) reg [3:0] ram[0:1023];
 always @(posedge clk)begin
  if(write_en)ram[write_addr]<=data;
  q<=ram[read_addr];
 end
endmodule
