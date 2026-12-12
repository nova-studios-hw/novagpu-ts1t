`timescale 1ns/1ps
// Stage10 streaming perspective UV and Z fragment stage.
// One reciprocal of sum(edge_i*inv_w_i) is shared by U and V *per pixel*.
// Triangle screen-space area reciprocal is computed only ONCE per triangle
// via the SAME 7-stage reciprocal pipeline, before the first pixel issues.
// 3 NR iterations; two 32x32 products for U/V, one for Z. There is no
// / or % in the active pixel path. One new pixel is accepted each clock
// after triangle setup, provided the output is not backpressured.
// Numerical model: 32-bit normalized mantissas, approximate Q16.16 UV,
// top-left coverage, Z16 truncated. Inexact versus exact division near
// texel or Z thresholds. Performance/timing on silicon not certified.
module nova_v1_stage12_uv_pipe_ref(
 input wire clk,rst_n,
 input wire cfg_valid,output wire cfg_ready,input wire [423:0] cfg_triangle,
 input wire pix_valid,output wire pix_ready,
 input wire [10:0] pix_x,input wire [9:0] pix_y,input wire [7:0] pix_index,
 output wire result_valid,input wire result_ready,
 output reg [7:0] result_index,
 output reg result_covered,result_degenerate,
 output reg signed [31:0] result_u_q16,result_v_q16,
 output reg [15:0] result_z16,
 output wire [3:0] result_tex_u,result_tex_v
);
 localparam EMPTY=2'd0,SETUP=2'd1,ACTIVE=2'd2;
 reg [1:0] phase;
 reg [423:0] triangle;
 reg [31:0] cached_area_recip;
 reg [6:0] cached_area_msb;
 reg [8:0] pending_pixels;
 wire setup_request=cfg_valid && cfg_ready;
 wire [423:0] t=setup_request?cfg_triangle:triangle;
 wire signed [15:0] x0=$signed({4'b0,t[11:0]});
 wire signed [15:0] y0=$signed({4'b0,t[23:12]});
 wire signed [15:0] x1=$signed({4'b0,t[35:24]});
 wire signed [15:0] y1=$signed({4'b0,t[47:36]});
 wire signed [15:0] x2=$signed({4'b0,t[59:48]});
 wire signed [15:0] y2=$signed({4'b0,t[71:60]});
 // 32 bits suffice for bounded 12-bit screen coordinates and 11/10-bit
 // sample locations: two 13*14-bit products, subtracted. No 48-bit DSP.
 function signed [31:0] edge_fn;
  input signed [15:0] ax,ay,bx,by;
  input [10:0] px;input [9:0] py;
  reg signed [15:0] dx,dy,rx,ry;
  begin
   dx=bx-ax;dy=by-ay;
   rx=$signed({4'b0,px,1'b0})+16'sd1-(ax<<<1);
   ry=$signed({5'b0,py,1'b0})+16'sd1-(ay<<<1);
   edge_fn=dx*ry-dy*rx;
  end
 endfunction
 function top_left;
  input signed [15:0] ax,ay,bx,by;
  begin top_left=(by<ay)||((by==ay)&&(bx>ax));end
 endfunction
 wire signed [31:0] e0=edge_fn(x1,y1,x2,y2,pix_x,pix_y);
 wire signed [31:0] e1=edge_fn(x2,y2,x0,y0,pix_x,pix_y);
 wire signed [31:0] e2=edge_fn(x0,y0,x1,y1,pix_x,pix_y);
 wire signed [33:0] signed_area=$signed(e0)+$signed(e1)+$signed(e2);
 wire flip=signed_area<0;
 wire signed [33:0] w0=flip?-$signed(e0):$signed(e0);
 wire signed [33:0] w1=flip?-$signed(e1):$signed(e1);
 wire signed [33:0] w2=flip?-$signed(e2):$signed(e2);
 wire signed [33:0] area=flip?-signed_area:signed_area;
 wire incl0=flip?top_left(x2,y2,x1,y1):top_left(x1,y1,x2,y2);
 wire incl1=flip?top_left(x0,y0,x2,y2):top_left(x2,y2,x0,y0);
 wire incl2=flip?top_left(x1,y1,x0,y0):top_left(x0,y0,x1,y1);
 wire covered=(area!=0)&&
   (w0>0||(w0==0&&incl0))&&
   (w1>0||(w1==0&&incl1))&&
   (w2>0||(w2==0&&incl2));
 // Registered front end: stage A computes edges/coverage; stage B
 // multiplies barycentric weights by triangle attributes; stage C starts
 // the normalized reciprocal. This avoids a long edge*attribute*encoder
 // path in one 74.25 MHz clock. Fully elastic under backpressure.
 reg fv0,fv1;
 reg signed [21:0] w00,w10,w20,area0;
 reg cov0_front,deg0_front,setup0_front;
 reg [7:0] index0_front;
 reg signed [63:0] nu1,nv1,ni1,nz1;
 reg [21:0] area1;
 reg cov1_front,deg1_front,setup1_front;
 reg [7:0] index1_front;
 wire rec_in_ready,rec_out_valid,rec_out_ready,rec_out_zero;
 wire front1_ready=(!fv1)||rec_in_ready;
 wire front0_ready=(!fv0)||front1_ready;
 wire take_pixel=pix_valid&&pix_ready;
 wire [31:0] u0=triangle[120+:32],v0=triangle[152+:32],i0=triangle[184+:32];
 wire [31:0] u1=triangle[216+:32],v1=triangle[248+:32],i1=triangle[280+:32];
 wire [31:0] u2=triangle[312+:32],v2=triangle[344+:32],i2=triangle[376+:32];
 wire [15:0] z0=triangle[72+:16],z1=triangle[88+:16],z2=triangle[104+:16];
 wire signed [63:0] new_nu=w00*$signed(u0)+w10*$signed(u1)+w20*$signed(u2);
 wire signed [63:0] new_nv=w00*$signed(v0)+w10*$signed(v1)+w20*$signed(v2);
 wire signed [63:0] new_ni=w00*$signed(i0)+w10*$signed(i1)+w20*$signed(i2);
 wire signed [63:0] new_nz=w00*$signed({1'b0,z0})+
                            w10*$signed({1'b0,z1})+
                            w20*$signed({1'b0,z2});
 wire [31:0] rec_r;
 wire [6:0] rec_msb;
 wire [203:0] rec_side;
 wire [63:0] abs_ni=ni1[63]?(~ni1+64'd1):ni1;
 wire [63:0] den_request=setup1_front?{{42{1'b0}},area1}:abs_ni;
 wire [203:0] rec_input_side={setup1_front,ni1[63],cov1_front,
                              deg1_front,index1_front,nu1,nv1,nz1};
 nova_v1_stage12_recip_pipe_ref #(.SIDE_W(204)) reciprocal(
  .clk(clk),.rst_n(rst_n),
  .in_valid(fv1),.in_ready(rec_in_ready),
  .in_denominator(den_request),.in_side(rec_input_side),
  .out_valid(rec_out_valid),.out_ready(rec_out_ready),
  .out_recip_q30(rec_r),.out_den_msb(rec_msb),
  .out_zero(rec_out_zero),.out_side(rec_side));
 wire rec_is_setup=rec_side[203];
 wire rec_den_negative=rec_side[202];
 wire rec_covered=rec_side[201];
 wire rec_degenerate=rec_side[200];
 wire [7:0] rec_index=rec_side[199:192];
 wire signed [63:0] rec_u=rec_side[191:128];
 wire signed [63:0] rec_v=rec_side[127:64];
 wire signed [63:0] rec_z=rec_side[63:0];
 // A single globally-stallable 3-stage tail follows the 7-stage reciprocal.
 reg [2:0] valid_tail;
 wire tail_advance=!valid_tail[2]||result_ready;
 assign rec_out_ready=tail_advance;
 assign cfg_ready=rst_n&&front0_ready&&
     (phase==EMPTY||(phase==ACTIVE&&pending_pixels==0))&&!pix_valid;
 assign pix_ready=rst_n&&phase==ACTIVE&&front0_ready&&!cfg_valid;
 assign result_valid=rst_n&&valid_tail[2];
 assign result_tex_u=result_u_q16[15:12];
 assign result_tex_v=result_v_q16[15:12];
 function [6:0] msb64;
  input [63:0] val;
  integer j;
  begin msb64=0;for(j=0;j<64;j=j+1)if(val[j])msb64=j;end
 endfunction
 function [31:0] mant64;
  input [63:0] val;
  input [6:0] pos;
  reg [63:0] tmp;
  begin
   if(pos>=30)tmp=val>>(pos-30);
   else tmp=val<<(30-pos);
   mant64=tmp[31:0];
  end
 endfunction
 function [31:0] clamp_q16;
  input [63:0] product;
  input signed [9:0] shift_bits;
  input negative;
  reg [127:0] mag;
  begin
   mag=0;
   if(shift_bits>=0)begin
    if(shift_bits<64)mag={64'b0,product}>>shift_bits;
   end else if(shift_bits>=-64)mag={64'b0,product}<<(-shift_bits);
   else mag={128{1'b1}};
   if(!negative)begin
    if(mag>128'h7fffffff)clamp_q16=32'h7fffffff;
    else clamp_q16=mag[31:0];
   end else begin
    if(mag>128'h80000000)clamp_q16=32'h80000000;
    else clamp_q16=-$signed(mag[31:0]);
   end
  end
 endfunction
 function [15:0] clamp_z;
  input [63:0] product;
  input signed [9:0] shift_bits;
  input negative;
  reg [127:0] mag;
  begin
   mag=0;
   if(shift_bits>=0)begin
    if(shift_bits<64)mag={64'b0,product}>>shift_bits;
   end else if(shift_bits>=-64)mag={64'b0,product}<<(-shift_bits);
   else mag={128{1'b1}};
   if(negative)clamp_z=0;
   else if(mag>=128'd65534)clamp_z=16'd65534;
   else clamp_z=mag[15:0];
  end
 endfunction
 reg [31:0] m_u0,m_v0,m_z0,r_q0,r_area0;
 reg [6:0] pos_u0,pos_v0,pos_z0,pos_q0,pos_area0;
 reg neg_u0,neg_v0,neg_z0,neg_q0,zero_q0,cov0,deg0;
 reg [7:0] idx0;
 reg [63:0] product_u1,product_v1,product_z1;
 reg signed [9:0] shift_u1,shift_v1,shift_z1;
 reg neg_u1,neg_v1,neg_z1,zero_q1,cov1,deg1;
 reg [7:0] idx1;
 wire [63:0] mag_u=rec_u[63]?(~rec_u+64'd1):rec_u;
 wire [63:0] mag_v=rec_v[63]?(~rec_v+64'd1):rec_v;
 wire [63:0] mag_z=rec_z[63]?(~rec_z+64'd1):rec_z;
 wire [6:0] msb_u=msb64(mag_u),msb_v=msb64(mag_v),msb_z=msb64(mag_z);
 wire out_pixel=rec_out_valid&&rec_out_ready&&!rec_is_setup;
 integer unused_dummy;
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin
   phase<=EMPTY;triangle<=0;
   cached_area_recip<=0;cached_area_msb<=0;pending_pixels<=0;
   fv0<=0;fv1<=0;
   w00<=0;w10<=0;w20<=0;area0<=0;
   cov0_front<=0;deg0_front<=0;setup0_front<=0;index0_front<=0;
   nu1<=0;nv1<=0;ni1<=0;nz1<=0;area1<=0;
   cov1_front<=0;deg1_front<=0;setup1_front<=0;index1_front<=0;
   valid_tail<=0;
   result_index<=0;result_covered<=0;result_degenerate<=0;
   result_u_q16<=0;result_v_q16<=0;result_z16<=16'hffff;
   m_u0<=0;m_v0<=0;m_z0<=0;r_q0<=0;r_area0<=0;
   pos_u0<=0;pos_v0<=0;pos_z0<=0;pos_q0<=0;pos_area0<=0;
   neg_u0<=0;neg_v0<=0;neg_z0<=0;neg_q0<=0;zero_q0<=0;cov0<=0;deg0<=0;idx0<=0;
   product_u1<=0;product_v1<=0;product_z1<=0;
   shift_u1<=0;shift_v1<=0;shift_z1<=0;
   neg_u1<=0;neg_v1<=0;neg_z1<=0;zero_q1<=0;cov1<=0;deg1<=0;idx1<=0;
  end else begin
   // Ordinary one-stage elastic registers. Invalid bubbles carry don't-care
   // data but never issue a reciprocal; valid is the only authority.
   if(front1_ready)begin
    fv1<=fv0;
    if(fv0)begin
     nu1<=new_nu;nv1<=new_nv;ni1<=new_ni;nz1<=new_nz;
     area1<=area0;
     cov1_front<=cov0_front;deg1_front<=deg0_front;
     setup1_front<=setup0_front;index1_front<=index0_front;
    end
   end
   if(front0_ready)begin
    fv0<=setup_request||take_pixel;
    if(setup_request||take_pixel)begin
     w00<=w0;w10<=w1;w20<=w2;area0<=area;
     cov0_front<=covered;deg0_front<=area==0;
     setup0_front<=setup_request;index0_front<=pix_index;
    end
   end
   if(setup_request)begin triangle<=cfg_triangle;phase<=SETUP;end
   if(rec_out_valid&&rec_out_ready&&rec_is_setup)begin
    cached_area_recip<=rec_r;
    cached_area_msb<=rec_msb;
    phase<=ACTIVE;
   end
   case({take_pixel,(result_valid&&result_ready)})
    2'b10:pending_pixels<=pending_pixels+1'b1;
    2'b01:pending_pixels<=pending_pixels-1'b1;
    default:begin end
   endcase
   if(tail_advance)begin
    valid_tail<={valid_tail[1:0],out_pixel};
    if(out_pixel)begin
     m_u0<=mant64(mag_u,msb_u);
     m_v0<=mant64(mag_v,msb_v);
     m_z0<=mant64(mag_z,msb_z);
     pos_u0<=msb_u;pos_v0<=msb_v;pos_z0<=msb_z;
     pos_q0<=rec_msb;pos_area0<=cached_area_msb;
     r_q0<=rec_r;r_area0<=cached_area_recip;
     neg_u0<=rec_u[63];neg_v0<=rec_v[63];neg_z0<=rec_z[63];
     neg_q0<=rec_den_negative;zero_q0<=rec_out_zero;
     cov0<=rec_covered;deg0<=rec_degenerate;idx0<=rec_index;
    end
    product_u1<=m_u0*r_q0;
    product_v1<=m_v0*r_q0;
    product_z1<=m_z0*r_area0;
    shift_u1<=10'sd44+$signed({3'b0,pos_q0})-$signed({3'b0,pos_u0});
    shift_v1<=10'sd44+$signed({3'b0,pos_q0})-$signed({3'b0,pos_v0});
    shift_z1<=10'sd60+$signed({3'b0,pos_area0})-$signed({3'b0,pos_z0});
    neg_u1<=neg_u0^neg_q0;neg_v1<=neg_v0^neg_q0;
    neg_z1<=neg_z0;zero_q1<=zero_q0;
    cov1<=cov0;deg1<=deg0;idx1<=idx0;
    result_index<=idx1;
    result_covered<=cov1;
    result_degenerate<=deg1;
    result_u_q16<=zero_q1?0:clamp_q16(product_u1,shift_u1,neg_u1);
    result_v_q16<=zero_q1?0:clamp_q16(product_v1,shift_v1,neg_v1);
    result_z16<=clamp_z(product_z1,shift_z1,neg_z1);
   end
  end
 end
endmodule
