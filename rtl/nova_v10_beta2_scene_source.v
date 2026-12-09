`timescale 1ns/1ps
// NovaGPU 1.0 ALPHA 4 - 3D CUBE + PIPELINED PRIMITIVE SETUP TIMING EXPERIMENT.
//  1. 8 moving 3D vertices + 4 directional-light ground-shadow projections.
//  2. Sequential perspective division and reciprocal Z per vertex.
//  3. 12 cube triangles + 2 planar hard-shadow triangles.
//  4. Per-pixel interpolated 1/Z Z-buffer (320*180*9) in inferred SRAM.
//  5. Per-pixel RGB565 color staging SRAM (320*180*16).
//  6. Ambient + directional face Lambert shading, flat per triangle.
//  7. Reads staged color in raster order into the existing 128-lane NEON
//     engine and double RGB565 video framebuffer. NOT a generic GPU/API.
// The renderer is pass-based; each triangle tests all 57600 pixels. It
// pipelines a synchronous RAM depth read -> test -> independent write.
// Data is NOT reset in RAM: each new frame first clears every address.
module nova_v10_beta2_scene_source(
  input wire clk,rst_n,start,
  output wire valid,input wire ready,output wire [15:0] color,
  output reg active,finished,fault,
  output reg [31:0] last_build_cycles,
  output reg [31:0] last_depth_writes,last_shadow_writes,
  output wire [31:0] last_ray_count,last_triangle_tests,last_ray_hits
);
  localparam WORDS=57600;
  // Explicit register boundaries replace the original single-cycle
  // prim_idx -> topology -> wide math -> Lambert shade -> pixel color chain.
  // No time exceptions: the target remains 13.470 ns (74.24 MHz).
  localparam IDLE=5'd0,CLEAR=5'd1,VERT_REQ=5'd2,VERT_WAIT=5'd3,
             TRI_PREP=5'd4,GX_REQ=5'd5,GX_WAIT=5'd6,
             GY_REQ=5'd7,GY_WAIT=5'd8,TRI_START=5'd9,DRAW=5'd10,
             FLUSH1=5'd11,FLUSH2=5'd12,FETCH=5'd13,SEND=5'd14,
             ERROR=5'd15,TRI_DELTA=5'd16,TRI_CROSS=5'd17,
             TRI_DECIDE=5'd18,TRI_LIGHT_DOT=5'd19,
             TRI_LIGHT_LEVEL=5'd20,TRI_LIGHT_COLOR=5'd21,
             TRI_Q_MUL=5'd22,TRI_PRODUCTS=5'd23,
             RAY_START=5'd24,RAY_WAIT=5'd25,COMPOSE=5'd26;
  reg [4:0] state;
  reg [7:0] frame_id;
  reg [3:0] phase,vert_idx,prim_idx;
  reg [15:0] clear_addr,raster_addr,stream_addr;
  reg [8:0] clear_x,draw_x,stream_x;
  reg [7:0] clear_y,draw_y,stream_y;
  reg [31:0] build_cycles,depth_writes,shadow_writes;

  function signed [9:0] sintab;
    input [3:0] idx;
    begin
      case(idx)
        4'd0:sintab=10'sd0;   4'd1:sintab=10'sd98;
        4'd2:sintab=10'sd181; 4'd3:sintab=10'sd237;
        4'd4:sintab=10'sd256; 4'd5:sintab=10'sd237;
        4'd6:sintab=10'sd181; 4'd7:sintab=10'sd98;
        4'd8:sintab=10'sd0;   4'd9:sintab=-10'sd98;
        4'd10:sintab=-10'sd181;4'd11:sintab=-10'sd237;
        4'd12:sintab=-10'sd256;4'd13:sintab=-10'sd237;
        4'd14:sintab=-10'sd181;4'd15:sintab=-10'sd98;
      endcase
    end
  endfunction
  wire signed [9:0] s=sintab(phase);
  wire signed [9:0] c=sintab(phase+4'd4);

  wire project_done,project_busy,project_fault;
  wire signed [11:0] projected_x,projected_y;
  wire [11:0] projected_q;
  wire signed [11:0] rotated_world_x,rotated_world_y,rotated_world_z;
  reg signed [11:0] world_x_v[0:7],world_y_v[0:7],world_z_v[0:7];
  wire [287:0] cube_world_bus;
  genvar g;
  generate for(g=0;g<8;g=g+1)begin: cube_pack
    assign cube_world_bus[g*36+:36]={world_z_v[g],world_y_v[g],world_x_v[g]};
  end endgenerate
  wire rt_ready,rt_done,rt_fault,rt_shadow_pixel;
  wire [31:0] rt_rays,rt_triangles,rt_hits;
  assign last_ray_count=rt_rays;
  assign last_triangle_tests=rt_triangles;
  assign last_ray_hits=rt_hits;
  nova_v10_beta2_ttu_shadow ttu(
    .clk(clk),.rst_n(rst_n),.start(state==RAY_START),
    .cube_vertices(cube_world_bus),.lookup_req(state==FETCH),
    .lookup_x(stream_x),.lookup_y(stream_y),.lookup_hit(rt_shadow_pixel),
    .ready(rt_ready),.done(rt_done),.fault(rt_fault),
    .rays_traced(rt_rays),.triangles_tested(rt_triangles),
    .shadow_samples(rt_hits)
  );
  nova_v10_alpha4_project_vertex projector(
    .clk(clk),.rst_n(rst_n),.start(state==VERT_REQ),
    .vertex_id(vert_idx),.sine(s),.cosine(c),
    .busy(project_busy),.done(project_done),
    .screen_x(projected_x),.screen_y(projected_y),
    .inverse_z(projected_q),
    .rotated_world_x(rotated_world_x),
    .rotated_world_y(rotated_world_y),
    .rotated_world_z(rotated_world_z),.fault(project_fault)
  );
  reg signed [11:0] x_vertex[0:11],y_vertex[0:11];
  reg [11:0] q_vertex[0:11];

  // Constant primitive topology: two top-face shadow triangles first,
  // followed by two triangles for each of the six cube faces.
  reg [3:0] ia,ib,ic;
  always @* begin
    case(prim_idx)
       4'd0:begin ia=8;ib=9;ic=11;end
       4'd1:begin ia=8;ib=11;ic=10;end
       4'd2:begin ia=2;ib=3;ic=7;end  // +Z
       4'd3:begin ia=2;ib=7;ic=6;end
       4'd4:begin ia=1;ib=0;ic=4;end  // -Z
       4'd5:begin ia=1;ib=4;ic=5;end
       4'd6:begin ia=3;ib=1;ic=5;end  // +X
       4'd7:begin ia=3;ib=5;ic=7;end
       4'd8:begin ia=0;ib=2;ic=6;end  // -X
       4'd9:begin ia=0;ib=6;ic=4;end
      4'd10:begin ia=6;ib=7;ic=5;end // +Y
      4'd11:begin ia=6;ib=5;ic=4;end
      4'd12:begin ia=0;ib=1;ic=3;end // -Y
      4'd13:begin ia=0;ib=3;ic=2;end
      default:begin ia=0;ib=0;ic=0;end
    endcase
  end
  wire signed [11:0] ax=x_vertex[ia],ay=y_vertex[ia];
  wire signed [11:0] bx=x_vertex[ib],by=y_vertex[ib];
  wire signed [11:0] cx=x_vertex[ic],cy=y_vertex[ic];
  wire [11:0] aq=q_vertex[ia],bq=q_vertex[ib],cq=q_vertex[ic];
  // Stage 1: latch indexed vertex reads, isolating prim_idx fan-out.
  reg signed [11:0] ax_r,ay_r,bx_r,by_r,cx_r,cy_r;
  reg [11:0] aq_r,bq_r,cq_r;
  wire signed [15:0] dx01=$signed(bx_r)-$signed(ax_r);
  wire signed [15:0] dy01=$signed(by_r)-$signed(ay_r);
  wire signed [15:0] dx12=$signed(cx_r)-$signed(bx_r);
  wire signed [15:0] dy12=$signed(cy_r)-$signed(by_r);
  wire signed [15:0] dx20=$signed(ax_r)-$signed(cx_r);
  wire signed [15:0] dy20=$signed(ay_r)-$signed(cy_r);
  wire signed [15:0] dx02=$signed(cx_r)-$signed(ax_r);
  wire signed [15:0] dy02=$signed(cy_r)-$signed(ay_r);
  wire signed [15:0] dq01=$signed({1'b0,bq_r})-$signed({1'b0,aq_r});
  wire signed [15:0] dq02=$signed({1'b0,cq_r})-$signed({1'b0,aq_r});
  // Stage 2: register edge/delta differences ahead of DSP products.
  reg signed [15:0] dx01_r,dy01_r,dx12_r,dy12_r;
  reg signed [15:0] dx20_r,dy20_r,dx02_r,dy02_r;
  reg signed [15:0] dq01_r,dq02_r;
  // Stage 3: register 32-bit multiplication results. Stage 4 only
  // subtracts their registered outputs (no multiply+subtract in a cycle).
  reg signed [31:0] area_mul0,area_mul1,gx_mul0,gx_mul1,gy_mul0,gy_mul1;
  reg signed [31:0] edge_mul00,edge_mul01,edge_mul10,edge_mul11;
  reg signed [31:0] edge_mul20,edge_mul21;
  wire signed [31:0] signed_area=area_mul0-area_mul1;
  wire signed [31:0] gx_base=gx_mul0-gx_mul1;
  wire signed [31:0] gy_base=gy_mul0-gy_mul1;
  wire signed [31:0] gx_num=gx_base<<<8;
  wire signed [31:0] gy_num=gy_base<<<8;
  reg signed [31:0] area_saved,gx_n,gy_n,grad_x,grad_y;
  reg clockwise;
  reg signed [31:0] edge_row0,edge_row1,edge_row2;
  reg signed [31:0] edge0,edge1,edge2;
  reg signed [15:0] ex0,ex1,ex2,ey0,ey1,ey2;
  reg signed [31:0] q_row,q_cur;
  reg [15:0] primitive_color;
  reg primitive_shadow;
  reg signed [19:0] face_dot_r;
  reg signed [19:0] dot_front_r,dot_side_r;
  reg [7:0] intensity_r;
  reg [15:0] base_color_r;
  reg signed [31:0] q_term_x,q_term_y;

  // Per-face flat Lambert shading in world-space after yaw rotation.
  // L=(+96,+200,-100) Q8.8; ambient term 72/256.
  wire signed [19:0] dot_front=$signed(s)*20'sd96-$signed(c)*20'sd100;
  wire signed [19:0] dot_side=$signed(c)*20'sd96+$signed(s)*20'sd100;
  wire signed [19:0] face_dot=
       prim_idx<4'd2 ? 20'sd0 :
       prim_idx<4'd4 ? dot_front_r :
       prim_idx<4'd6 ? -dot_front_r :
       prim_idx<4'd8 ? dot_side_r :
       prim_idx<4'd10 ? -dot_side_r :
       prim_idx<4'd12 ? 20'sd51200 : -20'sd51200;
  // Lighting uses separate face-dot, clamping, and RGB565 multiplication
  // cycles. This cuts the original ~23 ns prim_idx -> primitive_color path.
  wire signed [19:0] dot_int=face_dot_r>>>8;
  wire [7:0] intensity = dot_int<=0 ? 8'd72 :
                         dot_int>20'sd183 ? 8'd255 : 8'd72+dot_int[7:0];
  wire [15:0] base_color=prim_idx<4'd4 ? 16'h4e9f :
                           prim_idx<4'd6 ? 16'h4d7d :
                           prim_idx<4'd8 ? 16'hf3a6 :
                           prim_idx<4'd10 ? 16'hac5e :
                           prim_idx<4'd12 ? 16'hffd0 : 16'h79b0;
  function [15:0] shade565;
    input [15:0] base;
    input [7:0] level;
    reg [13:0] r,g,b;
    begin
      r=base[15:11]*level;
      g=base[10:5]*level;
      b=base[4:0]*level;
      shade565={r[12:8],g[13:8],b[12:8]};
    end
  endfunction
  wire [15:0] lit_color=shade565(base_color_r,intensity_r);

  wire [31:0] den_abs=area_saved[31] ? $unsigned(-area_saved) : $unsigned(area_saved);
  wire [31:0] div_numerator = (state==GX_REQ || state==GX_WAIT) ?
            (gx_n[31] ? $unsigned(-gx_n) : $unsigned(gx_n)) :
            (gy_n[31] ? $unsigned(-gy_n) : $unsigned(gy_n));
  wire div_start=(state==GX_REQ)||(state==GY_REQ);
  wire div_done,div_busy,div_zero;
  wire [31:0] div_result;
  nova_v10_alpha4_udiv #(.W(32)) grad_divider(
    .clk(clk),.rst_n(rst_n),.start(div_start),
    .numerator(div_numerator),.denominator(den_abs),
    .busy(div_busy),.done(div_done),.quotient(div_result),
    .divide_by_zero(div_zero)
  );
  wire xgrad_negative=gx_n[31]^area_saved[31];
  wire ygrad_negative=gy_n[31]^area_saved[31];
  wire signed [31:0] gx_signed=xgrad_negative ? -$signed(div_result) : $signed(div_result);
  wire signed [31:0] gy_signed=ygrad_negative ? -$signed(div_result) : $signed(div_result);

  wire inside_positive=(edge0>=0)&&(edge1>=0)&&(edge2>=0);
  wire inside_negative=(edge0<=0)&&(edge1<=0)&&(edge2<=0);
  wire inside_triangle=clockwise ? inside_negative : inside_positive;
  wire sample_hit=inside_triangle && (!primitive_shadow || draw_y>=8'd126);
  wire signed [31:0] q_integer=q_cur>>>8;
  // Quantize inverse depth to 9 bits (1024x9 M9K layout, not two M9Ks
  // per 1024 entries); depth precision ~4 units of the 12-bit reciprocal.
  wire [8:0] sample_q=primitive_shadow ? 9'd1 :
         q_integer<=0 ? 9'd0 :
         q_integer>32'sd2047 ? 9'd511 : q_integer[10:2];

  // RAM write: CLEAR wins during the explicitly separated clear phase.
  // Depth read is one cycle; stage 2 write is independent and delayed.
  (* ramstyle="M9K",ram_style="block" *) reg [8:0] zram[0:WORDS-1];
  (* ramstyle="M9K",ram_style="block" *) reg [15:0] colorram[0:WORDS-1];
  reg [8:0] z_read;
  reg [15:0] color_read,out_color;
  reg stage1_valid,stage1_hit,stage1_shadow;
  reg [15:0] stage1_addr,stage1_color;
  reg [8:0] stage1_q;
  reg stage2_write,stage2_shadow;
  reg [15:0] stage2_addr,stage2_color;
  reg [8:0] stage2_q;
  wire [15:0] bg_color = clear_y>=8'd126 ?
      ((clear_x[5]^clear_y[4]) ? 16'h5369:16'h42a7) : 16'h325f;
  always @(posedge clk) begin
    if(state==DRAW)z_read<=zram[raster_addr];
    if(state==FETCH)color_read<=colorram[stream_addr];
    if(state==CLEAR)begin
      zram[clear_addr]<=9'd0;
      colorram[clear_addr]<=bg_color;
    end else if(stage2_write)begin
      zram[stage2_addr]<=stage2_q;
      colorram[stage2_addr]<=stage2_color;
    end
  end
  always @(posedge clk) begin
    if(!rst_n)begin
      stage1_valid<=0;stage1_hit<=0;stage1_shadow<=0;
      stage1_addr<=0;stage1_color<=0;stage1_q<=0;
      stage2_write<=0;stage2_shadow<=0;
      stage2_addr<=0;stage2_color<=0;stage2_q<=0;
    end else begin
      stage1_valid<=(state==DRAW);
      if(state==DRAW)begin
        stage1_addr<=raster_addr;
        stage1_hit<=sample_hit;
        stage1_shadow<=primitive_shadow;
        stage1_color<=primitive_color;
        stage1_q<=sample_q;
      end
      stage2_write<=stage1_valid && stage1_hit && (stage1_q>z_read);
      if(stage1_valid)begin
        stage2_addr<=stage1_addr;
        stage2_color<=stage1_color;
        stage2_q<=stage1_q;
        stage2_shadow<=stage1_shadow;
      end
    end
  end
  assign valid=active && state==SEND;
  assign color=out_color;

  always @(posedge clk)begin
    if(!rst_n)begin
      state<=IDLE;active<=0;finished<=0;fault<=0;
      frame_id<=0;phase<=0;vert_idx<=0;prim_idx<=0;
      clear_addr<=0;raster_addr<=0;stream_addr<=0;
      clear_x<=0;draw_x<=0;clear_y<=0;draw_y<=0;stream_x<=0;stream_y<=0;
      out_color<=0;
      build_cycles<=0;depth_writes<=0;shadow_writes<=0;
      last_build_cycles<=0;last_depth_writes<=0;last_shadow_writes<=0;
      area_saved<=0;gx_n<=0;gy_n<=0;grad_x<=0;grad_y<=0;
      clockwise<=0;
      edge_row0<=0;edge_row1<=0;edge_row2<=0;
      edge0<=0;edge1<=0;edge2<=0;
      ex0<=0;ex1<=0;ex2<=0;ey0<=0;ey1<=0;ey2<=0;
      q_row<=0;q_cur<=0;primitive_color<=0;primitive_shadow<=0;
      ax_r<=0;ay_r<=0;bx_r<=0;by_r<=0;cx_r<=0;cy_r<=0;
      aq_r<=0;bq_r<=0;cq_r<=0;
      dx01_r<=0;dy01_r<=0;dx12_r<=0;dy12_r<=0;
      dx20_r<=0;dy20_r<=0;dx02_r<=0;dy02_r<=0;
      dq01_r<=0;dq02_r<=0;
      area_mul0<=0;area_mul1<=0;gx_mul0<=0;gx_mul1<=0;
      gy_mul0<=0;gy_mul1<=0;
      edge_mul00<=0;edge_mul01<=0;edge_mul10<=0;edge_mul11<=0;
      edge_mul20<=0;edge_mul21<=0;
      dot_front_r<=0;dot_side_r<=0;
      face_dot_r<=0;intensity_r<=0;base_color_r<=0;
      q_term_x<=0;q_term_y<=0;
    end else begin
      finished<=0;
      if(active && build_cycles!=32'hffffffff)build_cycles<=build_cycles+1'b1;
      if(stage2_write && depth_writes!=32'hffffffff)
        depth_writes<=depth_writes+1'b1;
      // Real TTU rays replace the original two fake projected-shadow passes.
      if(state==COMPOSE && rt_shadow_pixel &&
         (color_read==16'h5369 || color_read==16'h42a7) &&
         shadow_writes!=32'hffffffff)
        shadow_writes<=shadow_writes+1'b1;
      if(project_fault || div_zero || rt_fault) begin fault<=1;active<=0;state<=ERROR;end
      else case(state)
        IDLE:if(start && !active && !fault)begin
          active<=1;phase<=frame_id[7:4];frame_id<=frame_id+1'b1;
          clear_addr<=0;clear_x<=0;clear_y<=0;
          build_cycles<=0;depth_writes<=0;shadow_writes<=0;
          state<=CLEAR;
        end
        CLEAR:begin
          if(clear_addr==16'd57599)begin
            vert_idx<=0;state<=VERT_REQ;
          end else begin
            clear_addr<=clear_addr+1'b1;
            if(clear_x==9'd319)begin clear_x<=0;clear_y<=clear_y+1'b1;end
            else clear_x<=clear_x+1'b1;
          end
        end
        VERT_REQ:state<=VERT_WAIT;
        VERT_WAIT:if(project_done)begin
          x_vertex[vert_idx]<=projected_x;
          y_vertex[vert_idx]<=projected_y;
          q_vertex[vert_idx]<=projected_q;
          if(vert_idx<4'd8)begin
            world_x_v[vert_idx]<=rotated_world_x;
            world_y_v[vert_idx]<=rotated_world_y;
            world_z_v[vert_idx]<=rotated_world_z;
          end
          if(vert_idx==4'd11)begin
            // s/c are constant throughout a frame; compute face light
            // products once here, not within the prim_idx timing cone.
            dot_front_r<=dot_front;
            dot_side_r<=dot_side;
            // After all cube vertices have been registered, cast real rays.
            // The two old projected-shadow primitives (indices 0,1) are skipped.
            state<=RAY_START;
          end
          else begin vert_idx<=vert_idx+1'b1;state<=VERT_REQ;end
        end
        RAY_START:if(rt_ready)state<=RAY_WAIT;
        RAY_WAIT:if(rt_done)begin prim_idx<=4'd2;state<=TRI_PREP;end
        TRI_PREP:begin
          ax_r<=ax;ay_r<=ay;bx_r<=bx;by_r<=by;cx_r<=cx;cy_r<=cy;
          aq_r<=aq;bq_r<=bq;cq_r<=cq;
          state<=TRI_DELTA;
        end
        TRI_DELTA:begin
          dx01_r<=dx01;dy01_r<=dy01;
          dx12_r<=dx12;dy12_r<=dy12;
          dx20_r<=dx20;dy20_r<=dy20;
          dx02_r<=dx02;dy02_r<=dy02;
          dq01_r<=dq01;dq02_r<=dq02;
          state<=TRI_PRODUCTS;
        end
        TRI_PRODUCTS:begin
          area_mul0<=dx01_r*dy02_r;
          area_mul1<=dy01_r*dx02_r;
          gx_mul0<=dq01_r*dy02_r;
          gx_mul1<=dq02_r*dy01_r;
          gy_mul0<=dx01_r*dq02_r;
          gy_mul1<=dx02_r*dq01_r;
          edge_mul00<=dy01_r*$signed(ax_r);
          edge_mul01<=dx01_r*$signed(ay_r);
          edge_mul10<=dy12_r*$signed(bx_r);
          edge_mul11<=dx12_r*$signed(by_r);
          edge_mul20<=dy20_r*$signed(cx_r);
          edge_mul21<=dx20_r*$signed(cy_r);
          state<=TRI_CROSS;
        end
        TRI_CROSS:begin
          area_saved<=signed_area;
          gx_n<=gx_num;gy_n<=gy_num;
          clockwise<=signed_area<0;
          // Edge function values at (0,0), same 32-bit signed math.
          edge_row0<=edge_mul00-edge_mul01;
          edge_row1<=edge_mul10-edge_mul11;
          edge_row2<=edge_mul20-edge_mul21;
          ex0<=-dy01_r;ex1<=-dy12_r;ex2<=-dy20_r;
          ey0<=dx01_r;ey1<=dx12_r;ey2<=dx20_r;
          state<=TRI_DECIDE;
        end
        TRI_DECIDE:begin
          if(area_saved==0)begin
            if(prim_idx==4'd13)begin stream_addr<=0;stream_x<=0;stream_y<=0;state<=FETCH;end
            else begin prim_idx<=prim_idx+1'b1;state<=TRI_PREP;end
          end else state<=TRI_LIGHT_DOT;
        end
        TRI_LIGHT_DOT:begin
          face_dot_r<=face_dot;
          base_color_r<=base_color;
          primitive_shadow<=prim_idx<4'd2;
          state<=TRI_LIGHT_LEVEL;
        end
        TRI_LIGHT_LEVEL:begin
          intensity_r<=intensity;
          state<=TRI_LIGHT_COLOR;
        end
        TRI_LIGHT_COLOR:begin
          primitive_color<=primitive_shadow ? 16'h2124 : lit_color;
          if(primitive_shadow)begin
            grad_x<=0;grad_y<=0;state<=TRI_Q_MUL;
          end else state<=GX_REQ;
        end
        GX_REQ:state<=GX_WAIT;
        GX_WAIT:if(div_done)begin
          grad_x<=gx_signed;state<=GY_REQ;
        end
        GY_REQ:state<=GY_WAIT;
        GY_WAIT:if(div_done)begin
          grad_y<=gy_signed;state<=TRI_Q_MUL;
        end
        // Final Q setup: two separate DSP multiplies, then a registered sum.
        TRI_Q_MUL:begin
          q_term_x<=grad_x*$signed(ax_r);
          q_term_y<=grad_y*$signed(ay_r);
          state<=TRI_START;
        end
        TRI_START:begin
          draw_x<=0;draw_y<=0;raster_addr<=0;
          edge0<=edge_row0;edge1<=edge_row1;edge2<=edge_row2;
          if(primitive_shadow)begin q_row<=32'sd256;q_cur<=32'sd256;end
          else begin
            q_row<=($signed({12'd0,aq_r,8'd0})-q_term_x-q_term_y);
            q_cur<=($signed({12'd0,aq_r,8'd0})-q_term_x-q_term_y);
          end
          state<=DRAW;
        end
        DRAW:begin
          raster_addr<=raster_addr+1'b1;
          if(draw_x==9'd319)begin
            draw_x<=0;
            if(draw_y==8'd179)state<=FLUSH1;
            else begin
              draw_y<=draw_y+1'b1;
              edge_row0<=edge_row0+$signed(ey0);
              edge_row1<=edge_row1+$signed(ey1);
              edge_row2<=edge_row2+$signed(ey2);
              edge0<=edge_row0+$signed(ey0);
              edge1<=edge_row1+$signed(ey1);
              edge2<=edge_row2+$signed(ey2);
              q_row<=q_row+grad_y;
              q_cur<=q_row+grad_y;
            end
          end else begin
            draw_x<=draw_x+1'b1;
            edge0<=edge0+$signed(ex0);
            edge1<=edge1+$signed(ex1);
            edge2<=edge2+$signed(ex2);
            q_cur<=q_cur+grad_x;
          end
        end
        FLUSH1:state<=FLUSH2;
        FLUSH2:begin
          if(prim_idx==4'd13)begin stream_addr<=0;stream_x<=0;stream_y<=0;state<=FETCH;end
          else begin prim_idx<=prim_idx+1'b1;state<=TRI_PREP;end
        end
        FETCH:state<=COMPOSE;
        COMPOSE:begin
          // Separate the M9K output path from the shadow read and compositing.
          out_color<=(rt_shadow_pixel &&
                     (color_read==16'h5369 || color_read==16'h42a7))
                     ? 16'h2124 : color_read;
          state<=SEND;
        end
        SEND:if(valid && ready)begin
          if(stream_addr==16'd57599)begin
            last_build_cycles<=build_cycles;
            last_depth_writes<=depth_writes;
            last_shadow_writes<=shadow_writes;
            active<=0;finished<=1;state<=IDLE;
          end else begin
            stream_addr<=stream_addr+1'b1;
            if(stream_x==9'd319)begin
              stream_x<=0;stream_y<=stream_y+1'b1;
            end else stream_x<=stream_x+1'b1;
            state<=FETCH;
          end
        end
        ERROR:begin state<=ERROR;active<=0;end
        default:begin fault<=1;state<=ERROR;active<=0;end
      endcase
    end
  end
endmodule
