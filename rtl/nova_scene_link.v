`timescale 1ns/1ps
// 24 protocol lines of 512 bits. Sample at the center of each 2-pixel cell.
// The host transmits each protocol line on four consecutive image lines.
module nova_scene_link(
 input wire clk,rst_n,de,bit_in, frame_start,
 input wire [10:0] x,input wire [9:0] y,
 input wire boundary,input wire [4:0] read_row,
 output reg [511:0] record,output reg active,
 output reg [3:0] triangles, casters,
 output reg accepted, rejected
);
 reg [511:0] shift;
 (* ramstyle = "M9K, no_rw_check" *) reg [511:0] records[0:63];
 reg [31:0] crc;
 reg [4:0] expected_row;
 reg synced,front,pending;
 reg [3:0] pending_count,pending_casters;
 wire [4:0] row=y[6:2];
 wire sample=de && y<96 && y[1:0]==2 && x<1024 && x[0];
 wire [31:0] next_crc={crc[30:0],1'b0} ^
                       ((crc[31]^bit_in) ? 32'h04c11db7 : 32'h0);
 wire [511:0] word={shift[510:0],bit_in};
 // Footer has magic, counts, CRC, then zero padding, MSB first.
 wire [31:0] control_word=word[479:448];
 wire valid_header=word[511:480]==32'h4e475031 &&
                   control_word[31:8]==0 && control_word[3:0]!=0 &&
                   control_word[3:0]<=14 && control_word[7:4]<=12 &&
                   control_word[7:4]<=control_word[3:0];
 wire write_row=rst_n && !frame_start && sample && synced && !pending &&
                row==expected_row && row<23 && x==1023;
 always @(posedge clk)begin
  if(write_row)records[{!front,row}]<=word;
  record<=records[{front,read_row}];
 end
 always @(posedge clk)begin
  if(!rst_n)begin
   front<=0;pending<=0;active<=0;synced<=0;crc<=32'hffffffff;
   triangles<=0;casters<=0;accepted<=0;rejected<=0;expected_row<=0;
  end else begin
   accepted<=0;rejected<=0;
   if(boundary && pending)begin
    front<=!front;active<=1;triangles<=pending_count;casters<=pending_casters;pending<=0;
   end
   if(frame_start)begin synced<=!pending;expected_row<=0;crc<=32'hffffffff;end
   else if(sample && synced && !pending)begin
    shift<=word;
    if(row!=expected_row)synced<=0;
    else begin
     if(row!=23 || x<128)crc<=next_crc;
     if(x==1023)begin
      expected_row<=row+1'b1;
      if(row==23)begin
       synced<=0;
       if(valid_header && word[447:416]==crc)begin
        pending<=1;pending_count<=control_word[3:0];
        pending_casters<=control_word[7:4];accepted<=1;
       end else rejected<=1;
      end
     end
    end
   end
  end
 end
endmodule
