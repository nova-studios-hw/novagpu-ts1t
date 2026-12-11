`timescale 1ns/1ps
// Stage10 streaming perspective UV and Z fragment stage.
// One reciprocal of sum(edge_i*inv_w_i) is shared by U and V *per pixel*.
// Triangle screen-space area reciprocal is computed only ONCE per triangle
// via the SAME 12-stage reciprocal pipeline, before the first pixel issues.
// 3 NR iterations; two 32x32 products for U/V, one for Z. There is no
// / or % in the active pixel path. One new pixel is accepted each clock
// after triangle setup, provided the output is not backpressured.
// Numerical model: 32-bit normalized mantissas, approximate Q16.16 UV,
// top-left coverage, Z16 truncated. Inexact versus exact division near
// texel or Z thresholds. Performance/timing on silicon not certified.
module nova_v1_stage10_uv_pipe(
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
 // ETAPA13: balanced multi-cycle screen-space front end.
 // Throughput remains one fragment/clock; pipeline latency increases.
 // Previous implementation did edge multiply, signed-area correction,
 // attribute multiplications and three 64-bit product sums in 2 clocks.
 function top_left;
  input signed [15:0] ax,ay,bx,by;
  begin top_left=(by<ay)||((by==ay)&&(bx>ax));end
 endfunction
 wire signed [15:0] ed0x=x2-x1,ed0y=y2-y1;
 wire signed [15:0] ed1x=x0-x2,ed1y=y0-y2;
 wire signed [15:0] ed2x=x1-x0,ed2y=y1-y0;
 wire signed [15:0] px_half=$signed({4'b0,pix_x,1'b0})+16'sd1;
 wire signed [15:0] py_half=$signed({5'b0,pix_y,1'b0})+16'sd1;
 wire signed [15:0] er0x=px_half-(x1<<<1),er0y=py_half-(y1<<<1);
 wire signed [15:0] er1x=px_half-(x2<<<1),er1y=py_half-(y2<<<1);
 wire signed [15:0] er2x=px_half-(x0<<<1),er2y=py_half-(y0<<<1);
 wire [2:0] tl_fwd={top_left(x0,y0,x1,y1),
                    top_left(x2,y2,x0,y0),top_left(x1,y1,x2,y2)};
 wire [2:0] tl_rev={top_left(x1,y1,x0,y0),
                    top_left(x0,y0,x2,y2),top_left(x2,y2,x1,y1)};

 // D: register vertex-to-pixel differences; no products in this stage.
 reg fd;
 reg signed [15:0] dx_d[0:2],dy_d[0:2],rx_d[0:2],ry_d[0:2];
 reg [2:0] fwd_d,rev_d;
 reg setup_d;
 reg [7:0] index_d;

 // E: register independent edge products/differences.
 reg fe;
 reg signed [31:0] edge_e[0:2];
 reg [2:0] fwd_e,rev_e;
 reg setup_e;
 reg [7:0] index_e;
 wire signed [31:0] calc_e0=dx_d[0]*ry_d[0]-dy_d[0]*rx_d[0];
 wire signed [31:0] calc_e1=dx_d[1]*ry_d[1]-dy_d[1]*rx_d[1];
 wire signed [31:0] calc_e2=dx_d[2]*ry_d[2]-dy_d[2]*rx_d[2];

 // A: register signed area (the three 32-bit signed edges).
 reg fa;
 reg signed [31:0] edge_a[0:2];
 reg signed [33:0] signed_area_a;
 reg [2:0] fwd_a,rev_a;
 reg setup_a;
 reg [7:0] index_a;
 wire signed [33:0] sum_area=$signed(edge_e[0])+ 
                              $signed(edge_e[1])+$signed(edge_e[2]);

 // W: normalize orientation, top-left rule, coverage, truncated weights.
 reg fv0;
 reg signed [21:0] w00,w10,w20,area0;
 reg cov0_front,deg0_front,setup0_front;
 reg [7:0] index0_front;
 wire flip_a=signed_area_a<0;
 wire signed [33:0] abs_area_a=flip_a?-signed_area_a:signed_area_a;
 wire signed [33:0] weighted0=flip_a?-$signed(edge_a[0]):$signed(edge_a[0]);
 wire signed [33:0] weighted1=flip_a?-$signed(edge_a[1]):$signed(edge_a[1]);
 wire signed [33:0] weighted2=flip_a?-$signed(edge_a[2]):$signed(edge_a[2]);
 wire [2:0] incl_a=flip_a?rev_a:fwd_a;
 wire covered_a=(abs_area_a!=0)&&
   (weighted0>0||(weighted0==0&&incl_a[0]))&&
   (weighted1>0||(weighted1==0&&incl_a[1]))&&
   (weighted2>0||(weighted2==0&&incl_a[2]));

 // P: register each signed attribute product separately.
 reg fp;
 reg signed [63:0] pu0,pu1,pu2,pv0,pv1,pv2,pi0,pi1,pi2,pz0,pz1,pz2;
 reg [21:0] area_p;
 reg cov_p,deg_p,setup_p;
 reg [7:0] index_p;
 wire [31:0] u0=triangle[120+:32],v0=triangle[152+:32],i0=triangle[184+:32];
 wire [31:0] u1=triangle[216+:32],v1=triangle[248+:32],i1=triangle[280+:32];
 wire [31:0] u2=triangle[312+:32],v2=triangle[344+:32],i2=triangle[376+:32];
 wire [15:0] z0=triangle[72+:16],z1=triangle[88+:16],z2=triangle[104+:16];

 // S0 and S1: avoid two 64-bit additions in a single cycle.
 reg fs0,fv1;
 reg signed [63:0] su01,sv01,si01,sz01;
 reg signed [63:0] pu2_s0,pv2_s0,pi2_s0,pz2_s0;
 reg [21:0] area_s0;
 reg cov_s0,deg_s0,setup_s0;
 reg [7:0] index_s0;
 reg signed [63:0] nu1,nv1,ni1,nz1;
 reg [21:0] area1;
 reg cov1_front,deg1_front,setup1_front;
 reg [7:0] index1_front;
 wire rec_in_ready,rec_out_valid,rec_out_ready,rec_out_zero;
 reg f2_valid;
 reg [63:0] f2_den;
 reg [203:0] f2_side;
 wire f2_ready=!f2_valid||rec_in_ready;
 wire front1_ready=!fv1||f2_ready;
 wire sum0_ready=!fs0||front1_ready;
 wire prod_ready=!fp||sum0_ready;
 wire weight_ready=!fv0||prod_ready;
 wire area_ready=!fa||weight_ready;
 wire edge_ready=!fe||area_ready;
 wire diff_ready=!fd||edge_ready;
 wire take_pixel=pix_valid&&pix_ready;
 wire [31:0] rec_r;
 wire [6:0] rec_msb;
 wire [203:0] rec_side;
 wire [63:0] abs_ni=ni1[63]?(~ni1+64'd1):ni1;
 wire [63:0] den_request=setup1_front?{{42{1'b0}},area1}:abs_ni;
 wire [203:0] rec_input_side={setup1_front,ni1[63],cov1_front,
                              deg1_front,index1_front,nu1,nv1,nz1};
 nova_v1_stage10_recip_pipe #(.SIDE_W(204)) reciprocal(
  .clk(clk),.rst_n(rst_n),
  .in_valid(f2_valid),.in_ready(rec_in_ready),
  .in_denominator(f2_den),.in_side(f2_side),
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
 // A globally-stallable 5-stage tail (abs -> MSB -> norm -> MUL -> clamp).
 // The valid bit and payload move together even under backpressure.
 reg [6:0] valid_tail;
 wire tail_advance=!valid_tail[6]||result_ready;
 assign rec_out_ready=tail_advance;
 assign cfg_ready=rst_n&&diff_ready&&
     (phase==EMPTY||(phase==ACTIVE&&pending_pixels==0))&&!pix_valid;
 assign pix_ready=rst_n&&phase==ACTIVE&&diff_ready&&!cfg_valid;
 assign result_valid=rst_n&&valid_tail[6];
 assign result_tex_u=result_u_q16[15:12];
 assign result_tex_v=result_v_q16[15:12];
 function [6:0] msb64;
  input [63:0] V;
  reg [2:0] byte_idx,bit_idx;
  reg [7:0] selected;
  begin
   byte_idx[2]=|V[63:32];
   byte_idx[1]=byte_idx[2]?(|V[63:48]):(|V[31:16]);
   case(byte_idx[2:1])
    2'd0:byte_idx[0]=|V[15:8];
    2'd1:byte_idx[0]=|V[31:24];
    2'd2:byte_idx[0]=|V[47:40];
    default:byte_idx[0]=|V[63:56];
   endcase
   case(byte_idx)
    3'd0:selected=V[7:0];
    3'd1:selected=V[15:8];
    3'd2:selected=V[23:16];
    3'd3:selected=V[31:24];
    3'd4:selected=V[39:32];
    3'd5:selected=V[47:40];
    3'd6:selected=V[55:48];
    default:selected=V[63:56];
   endcase
   bit_idx[2]=|selected[7:4];
   bit_idx[1]=bit_idx[2]?(|selected[7:6]):(|selected[3:2]);
   bit_idx[0]=selected[{bit_idx[2:1],1'b1}];
   msb64={1'b0,byte_idx,bit_idx};
  end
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
 // ETAPA13: same saturation rules as Stage12 but without 128-bit barrel
 // shifters.  Magnitude is <= 64 bits after right shift. For a left shift
 // we compare before shifting and only materialize the low 32/16 bits.
 function [31:0] clamp_q16;
  input [63:0] product;
  input signed [9:0] shift_bits;
  input negative;
  reg [31:0] limit,low32;
  reg [63:0] mag64;
  reg [5:0] sh;
  reg overflow;
  begin
   limit=negative?32'h80000000:32'h7fffffff;
   low32=0;mag64=0;sh=0;overflow=0;
   if(shift_bits>=0)begin
    if(shift_bits<64)begin
     mag64=product>>shift_bits[5:0];
     overflow=mag64>{32'b0,limit};
     low32=mag64[31:0];
    end
   end else if(shift_bits < -10'sd64)begin
    overflow=1;
   end else if(shift_bits <= -10'sd32)begin
    overflow=(product!=0);
   end else begin
    sh=-shift_bits;
    overflow=product>({32'b0,limit}>>sh);
    low32=product[31:0]<<sh;
   end
   if(overflow)clamp_q16=limit;
   else if(negative)clamp_q16=-$signed(low32);
   else clamp_q16=low32;
  end
 endfunction
 function [15:0] clamp_z;
  input [63:0] product;
  input signed [9:0] shift_bits;
  input negative;
  reg [63:0] mag64;
  reg [15:0] low16;
  reg [5:0] sh;
  reg overflow;
  begin
   mag64=0;low16=0;sh=0;overflow=0;
   if(shift_bits>=0)begin
    if(shift_bits<64)begin
     mag64=product>>shift_bits[5:0];
     overflow=mag64>=64'd65534;
     low16=mag64[15:0];
    end
   end else if(shift_bits < -10'sd64)begin
    overflow=1;
   end else if(shift_bits <= -10'sd16)begin
    overflow=(product!=0);
   end else begin
    sh=-shift_bits;
    overflow=product>(64'd65533>>sh);
    low16=product[15:0]<<sh;
   end
   if(negative)clamp_z=0;
   else if(overflow)clamp_z=16'd65534;
   else clamp_z=low16;
  end
 endfunction
 // Stage14R: separate the variable barrel shifts and limit computation
 // from the final 64-bit compare/sign mux. The prior Stage14 had four
 // setup violations from shift_u3 to result_tex_u[3:0].
 // Modes: 0 right in range, 1 right >=64 (zero), 2 left < -64 (saturate),
 //        3 left -64..-32 (saturate iff nonzero), 4 left -31..-1.
 function [31:0] finish_q16;
  input [63:0] original,right_mag;
  input [31:0] left_mag,left_threshold;
  input [2:0] mode;
  input negative;
  reg [31:0] limit,low;
  reg overflow;
  begin
   limit=negative?32'h80000000:32'h7fffffff;
   low=0;overflow=0;
   case(mode)
    3'd0:begin overflow=right_mag>{32'b0,limit};low=right_mag[31:0];end
    3'd1:begin low=0;end
    3'd2:overflow=1;
    3'd3:overflow=(original!=0);
    default:begin overflow=original>{32'b0,left_threshold};low=left_mag;end
   endcase
   if(overflow)finish_q16=limit;
   else if(negative)finish_q16=-$signed(low);
   else finish_q16=low;
  end
 endfunction
 function [15:0] finish_z;
  input [63:0] original,right_mag;
  input [15:0] left_mag,left_threshold;
  input [2:0] mode;
  input negative;
  reg [15:0] low;
  reg overflow;
  begin
   low=0;overflow=0;
   case(mode)
    3'd0:begin overflow=right_mag>=64'd65534;low=right_mag[15:0];end
    3'd1:begin low=0;end
    3'd2:overflow=1;
    3'd3:overflow=(original!=0);
    default:begin overflow=original>{48'd0,left_threshold};low=left_mag;end
   endcase
   if(negative)finish_z=0;
   else if(overflow)finish_z=16'd65534;
   else finish_z=low;
  end
 endfunction
 wire [5:0] left_sh_u=-shift_u3;
 wire [5:0] left_sh_v=-shift_v3;
 wire [5:0] left_sh_z=-shift_z3;
 wire [2:0] mode_u_next=(shift_u3>=0)?
     ((shift_u3<10'sd64)?3'd0:3'd1):
     ((shift_u3< -10'sd64)?3'd2:
      ((shift_u3<= -10'sd32)?3'd3:3'd4));
 wire [2:0] mode_v_next=(shift_v3>=0)?
     ((shift_v3<10'sd64)?3'd0:3'd1):
     ((shift_v3< -10'sd64)?3'd2:
      ((shift_v3<= -10'sd32)?3'd3:3'd4));
 wire [2:0] mode_z_next=(shift_z3>=0)?
     ((shift_z3<10'sd64)?3'd0:3'd1):
     ((shift_z3< -10'sd64)?3'd2:
      ((shift_z3<= -10'sd16)?3'd3:3'd4));
 (* dont_retime *) reg [63:0] right_u4,right_v4,right_z4;
 (* dont_retime *) reg [63:0] original_u4,original_v4,original_z4;
 (* dont_retime *) reg [31:0] left_u4,left_v4,threshold_u4,threshold_v4;
 (* dont_retime *) reg [15:0] left_z4,threshold_z4;
 (* dont_retime *) reg [2:0] mode_u4,mode_v4,mode_z4;
 reg neg_u4,neg_v4,neg_z4,zero_q4,cov4,deg4;
 reg [7:0] idx4;

 // Tail 0: magnitude. Absolute values are kept at 64-bit width.
 reg [63:0] mag_u0,mag_v0,mag_z0;
 reg [31:0] q_r0,a_r0;
 reg [6:0] q_pos0,a_pos0;
 reg neg_u0,neg_v0,neg_z0,neg_q0,zero_q0,cov0,deg0;
 reg [7:0] idx0;
 // Tail 1: leading-one detection, separately registered.
 reg [63:0] mag_u1,mag_v1,mag_z1;
 reg [6:0] pos_u1,pos_v1,pos_z1,q_pos1,a_pos1;
 reg [31:0] q_r1,a_r1;
 reg neg_u1,neg_v1,neg_z1,neg_q1,zero_q1,cov1,deg1;
 reg [7:0] idx1;
 // Tail 2: 64-bit normalization barrel shifter, separately registered.
 reg [31:0] m_u2,m_v2,m_z2,q_r2,a_r2;
 reg [6:0] pos_u2,pos_v2,pos_z2,q_pos2,a_pos2;
 reg neg_u2,neg_v2,neg_z2,neg_q2,zero_q2,cov2,deg2;
 reg [7:0] idx2;
 // Tail 3: DSP products + exponent differences.
 reg [31:0] pp_u00;
 reg [31:0] pp_u01;
 reg [31:0] pp_u10;
 reg [31:0] pp_u11;
 reg [31:0] pp_v00;
 reg [31:0] pp_v01;
 reg [31:0] pp_v10;
 reg [31:0] pp_v11;
 reg [31:0] pp_z00;
 reg [31:0] pp_z01;
 reg [31:0] pp_z10;
 reg [31:0] pp_z11;
 reg [63:0] product_u3,product_v3,product_z3;
 reg signed [9:0] shift_u3,shift_v3,shift_z3;
 reg neg_u3,neg_v3,neg_z3,zero_q3,cov3,deg3;
 reg [7:0] idx3;
 wire [63:0] mag_u=rec_u[63]?(~rec_u+64'd1):rec_u;
 wire [63:0] mag_v=rec_v[63]?(~rec_v+64'd1):rec_v;
 wire [63:0] mag_z=rec_z[63]?(~rec_z+64'd1):rec_z;
 wire out_pixel=rec_out_valid&&rec_out_ready&&!rec_is_setup;
 reg signed [9:0] shift_u3_delay;
 reg signed [9:0] shift_v3_delay;
 reg signed [9:0] shift_z3_delay;
 reg neg_u3_delay;
 reg neg_v3_delay;
 reg neg_z3_delay;
 reg zero_q3_delay;
 reg cov3_delay;
 reg deg3_delay;
 reg [7:0] idx3_delay;

 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin
   phase<=EMPTY;triangle<=0;
   cached_area_recip<=0;cached_area_msb<=0;pending_pixels<=0;
   fd<=0;fe<=0;fa<=0;fv0<=0;fp<=0;fs0<=0;fv1<=0;
   f2_valid<=0;f2_den<=0;f2_side<=0;
   dx_d[0]<=0;dy_d[0]<=0;rx_d[0]<=0;ry_d[0]<=0;
   dx_d[1]<=0;dy_d[1]<=0;rx_d[1]<=0;ry_d[1]<=0;
   dx_d[2]<=0;dy_d[2]<=0;rx_d[2]<=0;ry_d[2]<=0;
   fwd_d<=0;rev_d<=0;setup_d<=0;index_d<=0;
   edge_e[0]<=0;edge_e[1]<=0;edge_e[2]<=0;
   fwd_e<=0;rev_e<=0;setup_e<=0;index_e<=0;
   edge_a[0]<=0;edge_a[1]<=0;edge_a[2]<=0;
   signed_area_a<=0;fwd_a<=0;rev_a<=0;setup_a<=0;index_a<=0;
   w00<=0;w10<=0;w20<=0;area0<=0;
   cov0_front<=0;deg0_front<=0;setup0_front<=0;index0_front<=0;
   pu0<=0;pu1<=0;pu2<=0;pv0<=0;pv1<=0;pv2<=0;
   pi0<=0;pi1<=0;pi2<=0;pz0<=0;pz1<=0;pz2<=0;
   area_p<=0;cov_p<=0;deg_p<=0;setup_p<=0;index_p<=0;
   su01<=0;sv01<=0;si01<=0;sz01<=0;
   pu2_s0<=0;pv2_s0<=0;pi2_s0<=0;pz2_s0<=0;
   area_s0<=0;cov_s0<=0;deg_s0<=0;setup_s0<=0;index_s0<=0;
   nu1<=0;nv1<=0;ni1<=0;nz1<=0;area1<=0;
   cov1_front<=0;deg1_front<=0;setup1_front<=0;index1_front<=0;
   valid_tail<=0;
   result_index<=0;result_covered<=0;result_degenerate<=0;
   result_u_q16<=0;result_v_q16<=0;result_z16<=16'hffff;
   mag_u0<=0;mag_v0<=0;mag_z0<=0;q_r0<=0;a_r0<=0;
   q_pos0<=0;a_pos0<=0;
   neg_u0<=0;neg_v0<=0;neg_z0<=0;neg_q0<=0;zero_q0<=0;cov0<=0;deg0<=0;idx0<=0;
   mag_u1<=0;mag_v1<=0;mag_z1<=0;q_r1<=0;a_r1<=0;
   pos_u1<=0;pos_v1<=0;pos_z1<=0;q_pos1<=0;a_pos1<=0;
   neg_u1<=0;neg_v1<=0;neg_z1<=0;neg_q1<=0;zero_q1<=0;cov1<=0;deg1<=0;idx1<=0;
   m_u2<=0;m_v2<=0;m_z2<=0;q_r2<=0;a_r2<=0;
   pos_u2<=0;pos_v2<=0;pos_z2<=0;q_pos2<=0;a_pos2<=0;
   neg_u2<=0;neg_v2<=0;neg_z2<=0;neg_q2<=0;zero_q2<=0;cov2<=0;deg2<=0;idx2<=0;
   product_u3<=0;product_v3<=0;product_z3<=0;
   shift_u3<=0;shift_v3<=0;shift_z3<=0;
   neg_u3<=0;neg_v3<=0;neg_z3<=0;zero_q3<=0;cov3<=0;deg3<=0;idx3<=0;
   right_u4<=0;right_v4<=0;right_z4<=0;
   original_u4<=0;original_v4<=0;original_z4<=0;
   left_u4<=0;left_v4<=0;left_z4<=0;
   threshold_u4<=0;threshold_v4<=0;threshold_z4<=0;
   mode_u4<=0;mode_v4<=0;mode_z4<=0;
   neg_u4<=0;neg_v4<=0;neg_z4<=0;
   zero_q4<=0;cov4<=0;deg4<=0;idx4<=0;
  end else begin
   // Independent elastic registers. Every data/valid tag advances only
   // when its successor is ready; no drop under reciprocal backpressure.
   // Elastic register isolates 64-bit sign correction from MSB detector.
   if(f2_ready)begin
    f2_valid<=fv1;
    if(fv1)begin f2_den<=den_request;f2_side<=rec_input_side;end
   end
   if(front1_ready)begin
    fv1<=fs0;
    if(fs0)begin
     nu1<=su01+pu2_s0;nv1<=sv01+pv2_s0;
     ni1<=si01+pi2_s0;nz1<=sz01+pz2_s0;
     area1<=area_s0;cov1_front<=cov_s0;deg1_front<=deg_s0;
     setup1_front<=setup_s0;index1_front<=index_s0;
    end
   end
   if(sum0_ready)begin
    fs0<=fp;
    if(fp)begin
     su01<=pu0+pu1;sv01<=pv0+pv1;
     si01<=pi0+pi1;sz01<=pz0+pz1;
     pu2_s0<=pu2;pv2_s0<=pv2;pi2_s0<=pi2;pz2_s0<=pz2;
     area_s0<=area_p;cov_s0<=cov_p;deg_s0<=deg_p;
     setup_s0<=setup_p;index_s0<=index_p;
    end
   end
   if(prod_ready)begin
    fp<=fv0;
    if(fv0)begin
     pu0<=w00*$signed(u0);pu1<=w10*$signed(u1);pu2<=w20*$signed(u2);
     pv0<=w00*$signed(v0);pv1<=w10*$signed(v1);pv2<=w20*$signed(v2);
     pi0<=w00*$signed(i0);pi1<=w10*$signed(i1);pi2<=w20*$signed(i2);
     pz0<=w00*$signed({1'b0,z0});
     pz1<=w10*$signed({1'b0,z1});
     pz2<=w20*$signed({1'b0,z2});
     area_p<=area0;cov_p<=cov0_front;deg_p<=deg0_front;
     setup_p<=setup0_front;index_p<=index0_front;
    end
   end
   if(weight_ready)begin
    fv0<=fa;
    if(fa)begin
     w00<=weighted0;w10<=weighted1;w20<=weighted2;
     area0<=abs_area_a;
     cov0_front<=covered_a;deg0_front<=abs_area_a==0;
     setup0_front<=setup_a;index0_front<=index_a;
    end
   end
   if(area_ready)begin
    fa<=fe;
    if(fe)begin
     edge_a[0]<=edge_e[0];edge_a[1]<=edge_e[1];edge_a[2]<=edge_e[2];
     signed_area_a<=sum_area;
     fwd_a<=fwd_e;rev_a<=rev_e;setup_a<=setup_e;index_a<=index_e;
    end
   end
   if(edge_ready)begin
    fe<=fd;
    if(fd)begin
     edge_e[0]<=calc_e0;edge_e[1]<=calc_e1;edge_e[2]<=calc_e2;
     fwd_e<=fwd_d;rev_e<=rev_d;setup_e<=setup_d;index_e<=index_d;
    end
   end
   if(diff_ready)begin
    fd<=setup_request||take_pixel;
    if(setup_request||take_pixel)begin
     dx_d[0]<=ed0x;dy_d[0]<=ed0y;rx_d[0]<=er0x;ry_d[0]<=er0y;
     dx_d[1]<=ed1x;dy_d[1]<=ed1y;rx_d[1]<=er1x;ry_d[1]<=er1y;
     dx_d[2]<=ed2x;dy_d[2]<=ed2y;rx_d[2]<=er2x;ry_d[2]<=er2y;
     fwd_d<=tl_fwd;rev_d<=tl_rev;
     setup_d<=setup_request;index_d<=pix_index;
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
    valid_tail<={valid_tail[5:0],out_pixel};
    // Capture the reciprocal output; register magnitude before encoder.
    if(out_pixel)begin
     mag_u0<=mag_u;mag_v0<=mag_v;mag_z0<=mag_z;
     q_r0<=rec_r;a_r0<=cached_area_recip;
     q_pos0<=rec_msb;a_pos0<=cached_area_msb;
     neg_u0<=rec_u[63];neg_v0<=rec_v[63];neg_z0<=rec_z[63];
     neg_q0<=rec_den_negative;zero_q0<=rec_out_zero;
     cov0<=rec_covered;deg0<=rec_degenerate;idx0<=rec_index;
    end
    // Leading-one detection. No barrel normalization in this cycle.
    mag_u1<=mag_u0;mag_v1<=mag_v0;mag_z1<=mag_z0;
    pos_u1<=msb64(mag_u0);pos_v1<=msb64(mag_v0);pos_z1<=msb64(mag_z0);
    q_r1<=q_r0;a_r1<=a_r0;q_pos1<=q_pos0;a_pos1<=a_pos0;
    neg_u1<=neg_u0;neg_v1<=neg_v0;neg_z1<=neg_z0;
    neg_q1<=neg_q0;zero_q1<=zero_q0;
    cov1<=cov0;deg1<=deg0;idx1<=idx0;
    // Barrel normalization. No magnitude/priority logic in this cycle.
    m_u2<=mant64(mag_u1,pos_u1);
    m_v2<=mant64(mag_v1,pos_v1);
    m_z2<=mant64(mag_z1,pos_z1);
    pos_u2<=pos_u1;pos_v2<=pos_v1;pos_z2<=pos_z1;
    q_r2<=q_r1;a_r2<=a_r1;q_pos2<=q_pos1;a_pos2<=a_pos1;
    neg_u2<=neg_u1;neg_v2<=neg_v1;neg_z2<=neg_z1;
    neg_q2<=neg_q1;zero_q2<=zero_q1;
    cov2<=cov1;deg2<=deg1;idx2<=idx1;
    // Products and exponent delta are independent and now registered.
    pp_u00<=m_u2[15:0]*q_r2[15:0];
    pp_u01<=m_u2[15:0]*q_r2[31:16];
    pp_u10<=m_u2[31:16]*q_r2[15:0];
    pp_u11<=m_u2[31:16]*q_r2[31:16];
    pp_v00<=m_v2[15:0]*q_r2[15:0];
    pp_v01<=m_v2[15:0]*q_r2[31:16];
    pp_v10<=m_v2[31:16]*q_r2[15:0];
    pp_v11<=m_v2[31:16]*q_r2[31:16];
    pp_z00<=m_z2[15:0]*a_r2[15:0];
    pp_z01<=m_z2[15:0]*a_r2[31:16];
    pp_z10<=m_z2[31:16]*a_r2[15:0];
    pp_z11<=m_z2[31:16]*a_r2[31:16];
    product_u3<=({pp_u11,pp_u00} + {16'd0,pp_u01,16'd0} + {16'd0,pp_u10,16'd0});
    product_v3<=({pp_v11,pp_v00} + {16'd0,pp_v01,16'd0} + {16'd0,pp_v10,16'd0});
    product_z3<=({pp_z11,pp_z00} + {16'd0,pp_z01,16'd0} + {16'd0,pp_z10,16'd0});
    shift_u3_delay<=10'sd44+$signed({3'b0,q_pos2})-$signed({3'b0,pos_u2});
    shift_v3_delay<=10'sd44+$signed({3'b0,q_pos2})-$signed({3'b0,pos_v2});
    shift_z3_delay<=10'sd60+$signed({3'b0,a_pos2})-$signed({3'b0,pos_z2});
    neg_u3_delay<=neg_u2^neg_q2;neg_v3_delay<=neg_v2^neg_q2;
    neg_z3_delay<=neg_z2;zero_q3_delay<=zero_q2;
    cov3_delay<=cov2;deg3_delay<=deg2;idx3_delay<=idx2;
    shift_u3<=shift_u3_delay;
    shift_v3<=shift_v3_delay;
    shift_z3<=shift_z3_delay;
    neg_u3<=neg_u3_delay;
    neg_v3<=neg_v3_delay;
    neg_z3<=neg_z3_delay;
    zero_q3<=zero_q3_delay;
    cov3<=cov3_delay;
    deg3<=deg3_delay;
    idx3<=idx3_delay;
    // First cycle of the clamp: variable shifts and thresholds only.
    original_u4<=product_u3;original_v4<=product_v3;original_z4<=product_z3;
    right_u4<=product_u3>>shift_u3[5:0];
    right_v4<=product_v3>>shift_v3[5:0];
    right_z4<=product_z3>>shift_z3[5:0];
    left_u4<=product_u3[31:0]<<left_sh_u;
    left_v4<=product_v3[31:0]<<left_sh_v;
    left_z4<=product_z3[15:0]<<left_sh_z;
    threshold_u4<=(neg_u3?32'h80000000:32'h7fffffff)>>left_sh_u;
    threshold_v4<=(neg_v3?32'h80000000:32'h7fffffff)>>left_sh_v;
    threshold_z4<=16'd65533>>left_sh_z;
    mode_u4<=mode_u_next;mode_v4<=mode_v_next;mode_z4<=mode_z_next;
    neg_u4<=neg_u3;neg_v4<=neg_v3;neg_z4<=neg_z3;
    zero_q4<=zero_q3;cov4<=cov3;deg4<=deg3;idx4<=idx3;
    // Second cycle: comparisons, saturation, sign and final pixel index.
    result_index<=idx4;
    result_covered<=cov4;
    result_degenerate<=deg4;
    result_u_q16<=zero_q4?0:finish_q16(original_u4,right_u4,left_u4,threshold_u4,mode_u4,neg_u4);
    result_v_q16<=zero_q4?0:finish_q16(original_v4,right_v4,left_v4,threshold_v4,mode_v4,neg_v4);
    result_z16<=finish_z(original_z4,right_z4,left_z4,threshold_z4,mode_z4,neg_z4);
   end
  end
 end
endmodule
