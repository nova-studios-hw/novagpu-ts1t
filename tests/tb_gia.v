`timescale 1ns/1ps
module tb_gia;
 reg clk=0,rst=0,iv=0,ready=1;
 reg [15:0] frame_id=0;reg signed [15:0] pos=0;
 wire ir,ov,trusted,pred;wire signed [17:0] px;wire [1:0] score;
 gia_predictor #(.INDEX_BITS(1)) d(.clk(clk),.rst_n(rst),.obs_valid(iv),.obs_ready(ir),
 .object_id(8'd0),.frame_id(frame_id),.x(pos),.y(16'd0),.z(16'd0),.out_valid(ov),
 .out_ready(ready),.trusted(trusted),.prediction_valid(pred),.px(px),.confidence(score));
 always #5 clk=!clk;
 task sample(input [15:0] f,input signed [15:0] x,input signed [17:0] want,input [1:0] conf);
 begin @(negedge clk);frame_id=f;pos=x;iv=1;ready=0;if(!ir)$fatal(1,"not ready");
 @(negedge clk);iv=0;while(!ov)@(negedge clk);
 repeat(3)begin if(px!==want || score!==conf || trusted!==(conf>=2))$fatal(1,"prediction");
 if(ir)$fatal(1,"overwrite");@(negedge clk);end ready=1;@(negedge clk);end endtask
 initial begin repeat(3)@(negedge clk);rst=1;
 sample(0,-6,-6,0);sample(1,-4,-2,0);sample(2,-2,0,1);sample(3,0,2,2);
 sample(9,100,100,0);$display("PASS GIA prediction, trust, discontinuity and stalled output");$finish;end
endmodule
