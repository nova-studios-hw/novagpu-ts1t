module tb_pva_exhaustive;
 reg [15:0] rgb;
 wire [15:0] corrected;
 integer i,r,g,b;
 pva_color_v05 dut(1'b1,rgb,corrected);
 initial begin
  for(i=0;i<65536;i=i+1)begin
   rgb=i; #1; r=rgb[15:11];g=rgb[10:5];b=rgb[4:0];
   if(corrected[15:11]!==r*r/31 || corrected[10:5]!==g*g/63 || corrected[4:0]!==b*b/31)
    $fatal(1,"RGB565 %h",rgb);
  end
  $display("PASS 65536 RGB565"); $finish;
 end
endmodule
