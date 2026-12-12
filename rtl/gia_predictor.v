`timescale 1ns/1ps
// GIA: advisory 3D constant-velocity predictor, one observation per object per frame.
// Signed 16-bit positions; signed 18-bit predictions (no truncation or saturation).
module gia_predictor #(parameter INDEX_BITS=3, TOLERANCE=2)(
 input wire clk,rst_n,
 input wire obs_valid,output wire obs_ready,
 input wire [7:0] object_id,input wire [15:0] frame_id,
 input wire signed [15:0] x,y,z,
 output reg out_valid,input wire out_ready,
 output reg [7:0] out_id,output reg [15:0] out_frame,
 output reg prediction_valid,output reg trusted,output reg [1:0] confidence,
 output reg signed [17:0] px,py,pz
);
 localparam N=1<<INDEX_BITS;
 reg [N-1:0] live,previous_prediction;
 reg [7:0] tags[0:N-1];
 reg [15:0] frames[0:N-1];
 reg signed [15:0] hx[0:N-1],hy[0:N-1],hz[0:N-1];
 reg signed [17:0] ex[0:N-1],ey[0:N-1],ez[0:N-1];
 reg [1:0] scores[0:N-1];
 wire [INDEX_BITS-1:0] idx=object_id[INDEX_BITS-1:0];
 wire [15:0] expected_frame=frames[idx]+16'd1;
 wire consecutive=live[idx]&&tags[idx]==object_id&&frame_id==expected_frame;
 wire signed [17:0] sx={{2{x[15]}},x},sy={{2{y[15]}},y},sz={{2{z[15]}},z};
 wire signed [17:0] oldx={{2{hx[idx][15]}},hx[idx]},oldy={{2{hy[idx][15]}},hy[idx]},oldz={{2{hz[idx][15]}},hz[idx]};
 wire signed [17:0] nx=(sx<<<1)-oldx,ny=(sy<<<1)-oldy,nz=(sz<<<1)-oldz;
 wire signed [18:0] dx=$signed({sx[17],sx})-$signed({ex[idx][17],ex[idx]});
 wire signed [18:0] dy=$signed({sy[17],sy})-$signed({ey[idx][17],ey[idx]});
 wire signed [18:0] dz=$signed({sz[17],sz})-$signed({ez[idx][17],ez[idx]});
 localparam signed [18:0] LIMIT=TOLERANCE;
 reg signed [18:0] err_x,err_y,err_z;
 reg [1:0] prior_score;
 reg eligible,successive,pending;
 reg [INDEX_BITS-1:0] accepted_index;
 wire accurate=(err_x>=-LIMIT&&err_x<=LIMIT&&err_y>=-LIMIT&&err_y<=LIMIT&&err_z>=-LIMIT&&err_z<=LIMIT);
 reg [1:0] score;
 always @* begin
 score=0;
 if(eligible&&accurate)
 score=(prior_score==3)?2'd3:prior_score+2'd1;
 end
 assign obs_ready=rst_n&&!pending&&(!out_valid||out_ready);
 always @(posedge clk) begin
 if(!rst_n) begin
 pending<=0;live<=0;previous_prediction<=0;out_valid<=0;out_id<=0;out_frame<=0;
 prediction_valid<=0;trusted<=0;confidence<=0;px<=0;py<=0;pz<=0;
 end else begin
 if(out_valid&&out_ready)out_valid<=0;
 if(pending)begin
 pending<=0;out_valid<=1;confidence<=score;trusted<=successive&&score>=2;
 scores[accepted_index]<=score;
 end
 if(obs_valid&&obs_ready)begin
 pending<=1;accepted_index<=idx;prior_score<=scores[idx];
 eligible<=consecutive&&previous_prediction[idx];successive<=consecutive;
 err_x<=dx;err_y<=dy;err_z<=dz;
 out_id<=object_id;out_frame<=frame_id+16'd1;
 prediction_valid<=consecutive;
 px<=consecutive?nx:sx;py<=consecutive?ny:sy;pz<=consecutive?nz:sz;
 live[idx]<=1;tags[idx]<=object_id;frames[idx]<=frame_id;
 hx[idx]<=x;hy[idx]<=y;hz[idx]<=z;
 previous_prediction[idx]<=consecutive;
 ex[idx]<=consecutive?nx:sx;ey[idx]<=consecutive?ny:sy;ez[idx]<=consecutive?nz:sz;
 end end end
endmodule
