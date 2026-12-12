`timescale 1ns/1ps
// Non-neural midpoint frame interpolation, two complete square frames.
// Raster-ordered RGB565, depth, object tag and signed integer motion towards other frame.
module mvu_interpolate #(parameter B=3, DEPTH_EPS=4, PIPELINE=0)(
 input wire clk,rst_n,start,output wire start_ready,
 input wire pixel_valid,output wire pixel_ready,input wire [15:0] pixel_color,pixel_depth,
 input wire [7:0] pixel_object,input wire signed [7:0] motion_x,motion_y,
 output reg out_valid,input wire out_ready,output reg [2*B-1:0] out_index,
 output reg [15:0] out_color,output reg [1:0] out_quality,
 output reg done,output reg [31:0] holes,one_side,blended,depth_selected,collisions
);
 localparam N=1<<(2*B),SIDE=1<<B;
 localparam IDLE=0,INPUT=1,EMIT=2,DRAIN=3, INPUT_COMMIT=4, READ=5, CLASSIFY=6, SEND=7, ACCEPT=8, INPUT_READ=9;
 reg [3:0] state;
 reg [15:0] in_color,in_depth;
 reg [7:0] in_object;
 reg [2*B-1:0] in_target;
 reg in_inside;
 // R6.2 separates the variable target lookup from depth comparison/writeback.
 // Input payload, side, idx and target stay fixed until INPUT_COMMIT completes.
 reg [15:0] in_old_depth;
 reg in_old_valid;
 wire [15:0] pc=PIPELINE ? in_color:pixel_color, pd=PIPELINE ? in_depth:pixel_depth;
 wire [7:0] po=PIPELINE ? in_object:pixel_object;
 reg [15:0] c0q,c1q,d0q,d1q,fbq;
 reg [7:0] o0q,o1q;
 reg v0q,v1q,nearq,firstq,sameq;
 reg [15:0] avgq;
 wire [16:0] diffq=d0q>=d1q?{1'b0,d0q}-{1'b0,d1q}:{1'b0,d1q}-{1'b0,d0q};
 reg side;
 reg [2*B-1:0] idx,emit_idx;
 reg [N-1:0] valid0,valid1;
 reg [15:0] color0[0:N-1],color1[0:N-1],depth0[0:N-1],depth1[0:N-1],fallback[0:N-1];
 reg [7:0] obj0[0:N-1],obj1[0:N-1];
 wire signed [B+8:0] tx=$signed({1'b0,idx[B-1:0]})+($signed(motion_x)>>>1);
 wire signed [B+8:0] ty=$signed({1'b0,idx[2*B-1:B]})+($signed(motion_y)>>>1);
 wire inside_image=tx>=0&&ty>=0&&tx<SIDE&&ty<SIDE;
 wire [2*B-1:0] target={ty[B-1:0],tx[B-1:0]};
 wire [2*B-1:0] write_target=PIPELINE ? in_target:target;
 wire write_inside=PIPELINE ? in_inside:inside_image;
 wire [15:0] d0=depth0[emit_idx],d1=depth1[emit_idx];
 wire [16:0] diff=d0>=d1?{1'b0,d0}-{1'b0,d1}:{1'b0,d1}-{1'b0,d0};
 function [15:0] average;
 input [15:0] a,b;
 reg [5:0] r,bl;
 reg [6:0] g;
 begin r={1'b0,a[15:11]}+{1'b0,b[15:11]};g={1'b0,a[10:5]}+{1'b0,b[10:5]};bl={1'b0,a[4:0]}+{1'b0,b[4:0]};average={r[5:1],g[6:1],bl[5:1]};end
 endfunction
 assign start_ready=rst_n&&state==IDLE;
 assign pixel_ready=rst_n&&state==INPUT;
 always @(posedge clk)begin
 if(!rst_n)begin state<=IDLE;side<=0;idx<=0;emit_idx<=0;in_old_depth<=0;in_old_valid<=0;valid0<=0;valid1<=0;out_valid<=0;out_index<=0;out_color<=0;out_quality<=0;done<=0;holes<=0;one_side<=0;blended<=0;depth_selected<=0;collisions<=0;end
 else begin
 if(!PIPELINE)done<=0;
 case(state)
 IDLE:if(start)begin done<=0;side<=0;idx<=0;emit_idx<=0;valid0<=0;valid1<=0;holes<=0;one_side<=0;blended<=0;depth_selected<=0;collisions<=0;state<=INPUT;end
 INPUT:if(PIPELINE&&pixel_valid)begin
 in_color<=pixel_color;in_depth<=pixel_depth;in_object<=pixel_object;
 in_target<=target;in_inside<=inside_image;state<=INPUT_READ;
 end else if(!PIPELINE&&pixel_valid)begin
 if(side)fallback[idx]<=pixel_color;
 if(inside_image)begin
 if(!side)begin
 if(valid0[target])collisions<=collisions+1;
 if(!valid0[target]||pixel_depth<depth0[target])begin valid0[target]<=1;color0[target]<=pixel_color;depth0[target]<=pixel_depth;obj0[target]<=pixel_object;end
 end else begin
 if(valid1[target])collisions<=collisions+1;
 if(!valid1[target]||pixel_depth<depth1[target])begin valid1[target]<=1;color1[target]<=pixel_color;depth1[target]<=pixel_depth;obj1[target]<=pixel_object;end
 end
 end
 if(idx==N-1)begin idx<=0;if(side)state<=EMIT;else side<=1;end else idx<=idx+1;
 end
 INPUT_READ:begin
 in_old_depth<=side?depth1[in_target]:depth0[in_target];
 in_old_valid<=side?valid1[in_target]:valid0[in_target];
 state<=INPUT_COMMIT;
 end
 INPUT_COMMIT:begin
 if(side)fallback[idx]<=pc;
 if(write_inside)begin
 if(!side)begin
 if(in_old_valid)collisions<=collisions+1;
 if(!in_old_valid||pd<in_old_depth)begin valid0[write_target]<=1;color0[write_target]<=pc;depth0[write_target]<=pd;obj0[write_target]<=po;end
 end else begin
 if(in_old_valid)collisions<=collisions+1;
 if(!in_old_valid||pd<in_old_depth)begin valid1[write_target]<=1;color1[write_target]<=pc;depth1[write_target]<=pd;obj1[write_target]<=po;end
 end
 end
 if(idx==N-1)begin idx<=0;if(side)state<=READ;else begin side<=1;state<=INPUT;end end else begin idx<=idx+1;state<=INPUT;end
 end
 READ:begin
 c0q<=color0[emit_idx];c1q<=color1[emit_idx];d0q<=depth0[emit_idx];d1q<=depth1[emit_idx];
 o0q<=obj0[emit_idx];o1q<=obj1[emit_idx];v0q<=valid0[emit_idx];v1q<=valid1[emit_idx];fbq<=fallback[emit_idx];state<=CLASSIFY;
 end
 CLASSIFY:begin
 nearq<=diffq<=DEPTH_EPS;firstq<=d0q<d1q;sameq<=o0q==o1q;avgq<=average(c0q,c1q);state<=SEND;
 end
 SEND:begin
 out_valid<=1;out_index<=emit_idx;
 if(v0q&&v1q)begin
 if(sameq&&nearq)begin out_color<=avgq;out_quality<=3;blended<=blended+1;end
 else begin out_color<=firstq?c0q:c1q;out_quality<=2;depth_selected<=depth_selected+1;end
 end else if(v0q||v1q)begin out_color<=v0q?c0q:c1q;out_quality<=1;one_side<=one_side+1;end
 else begin out_color<=fbq;out_quality<=0;holes<=holes+1;end
 state<=ACCEPT;
 end
 ACCEPT:if(out_valid&&out_ready)begin
 out_valid<=0;
 if(emit_idx==N-1)begin done<=1;state<=IDLE;end
 else begin emit_idx<=emit_idx+1'b1;state<=READ;end
 end
 EMIT:if(!out_valid||out_ready)begin
 out_valid<=1;out_index<=emit_idx;
 if(valid0[emit_idx]&&valid1[emit_idx])begin
 if(obj0[emit_idx]==obj1[emit_idx]&&diff<=DEPTH_EPS)begin out_color<=average(color0[emit_idx],color1[emit_idx]);out_quality<=3;blended<=blended+1;end
 else begin out_color<=d0<d1?color0[emit_idx]:color1[emit_idx];out_quality<=2;depth_selected<=depth_selected+1;end
 end else if(valid0[emit_idx]||valid1[emit_idx])begin out_color<=valid0[emit_idx]?color0[emit_idx]:color1[emit_idx];out_quality<=1;one_side<=one_side+1;end
 else begin out_color<=fallback[emit_idx];out_quality<=0;holes<=holes+1;end
 if(emit_idx==N-1)state<=DRAIN;else emit_idx<=emit_idx+1;
 end
 DRAIN:if(out_valid&&out_ready)begin out_valid<=0;done<=1;state<=IDLE;end
 default:state<=IDLE;
 endcase
 end end
endmodule
