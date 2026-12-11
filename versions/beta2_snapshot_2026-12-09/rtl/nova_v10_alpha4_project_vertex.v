`timescale 1ns/1ps
// Perspective 3D vertex transform. World coordinates are signed Q8.8.
// 8 cube corners plus 4 directional-light hard-shadow projected top corners.
// DSP-bound rotation is broken into registered stages so that a change in
// frame phase never traverses a DSP multiplier, multiple adders, and control
// state decode in the SAME 13.470 ns clock cycle.
// Actual hardware division runs over multiple cycles, NOT pre-rendered points.
// Projection: x=160+trunc(220*X/Z), y=100-trunc(220*Y/Z).
// Inverse depth Q0-ish: q=floor(2^20/Z), for Z in Q8.8; higher is nearer.
module nova_v10_alpha4_project_vertex(
  input wire clk,rst_n,start,
  input wire [3:0] vertex_id,
  input wire signed [9:0] sine, cosine,
  output reg busy,done,
  output reg signed [11:0] screen_x, screen_y,
  output reg [11:0] inverse_z,
  output reg signed [11:0] rotated_world_x,rotated_world_y,rotated_world_z,
  output reg fault
);
  localparam IDLE=4'd0,X_REQ=4'd1,X_WAIT=4'd2,
             Y_REQ=4'd3,Y_WAIT=4'd4,Z_REQ=4'd5,Z_WAIT=4'd6,
             ROT_PRODUCT=4'd7,ROT_SUM=4'd8,ROT_LOAD=4'd9;
  reg [3:0] state;
  wire is_shadow=vertex_id[3];
  wire signed [11:0] world_x=vertex_id[0] ? 12'sd240 : -12'sd240;
  wire signed [11:0] world_z=vertex_id[1] ? 12'sd240 : -12'sd240;
  wire signed [11:0] world_y=(vertex_id[2] || is_shadow) ? 12'sd210 : -12'sd210;

  // Stage A: sample the vertex and trigonometry from the scene source.
  // This isolates phase->sine/cosine ROM and vertex decoding from the DSPs.
  reg signed [11:0] wx_r,wz_r,wy_r;
  reg signed [9:0] sine_r,cosine_r;
  reg shadow_r;
  // Stage B: independently registered DSP products (26-bit signed, matching
  // the original expression context, before any addition/subtraction).
  reg signed [25:0] xcos_r,zsin_r,zcos_r,xsin_r;
  // Stage C: signed sums, arithmetic >>8; both results registered.
  reg signed [15:0] rx_rot_r,rz_rot_r;
  // Stage D: shadow offset, camera Z offset, near-plane comparison.
  wire signed [15:0] rx_project=rx_rot_r+(shadow_r ? 16'sd245 : 16'sd0);
  wire signed [15:0] rz_project=rz_rot_r+(shadow_r ? 16'sd245 : 16'sd0);
  wire signed [15:0] z_project=16'sd1200+rz_project;

  reg signed [15:0] vx,vy;
  reg [15:0] vz;
  wire [15:0] abs_x=vx[15] ? $unsigned(-vx) : $unsigned(vx);
  wire [15:0] abs_y=vy[15] ? $unsigned(-vy) : $unsigned(vy);
  wire [31:0] dividend=(state==X_REQ) ? ({16'd0,abs_x}*32'd220) :
                       (state==Y_REQ) ? ({16'd0,abs_y}*32'd220) : 32'd1048576;
  wire [31:0] denominator={16'd0,vz};
  wire divide_start=(state==X_REQ)||(state==Y_REQ)||(state==Z_REQ);
  wire div_busy,div_done,div_zero;
  wire [31:0] div_q;
  nova_v10_alpha4_udiv #(.W(32)) divider(
    .clk(clk),.rst_n(rst_n),.start(divide_start),
    .numerator(dividend),.denominator(denominator),
    .busy(div_busy),.done(div_done),.quotient(div_q),
    .divide_by_zero(div_zero)
  );
  always @(posedge clk)begin
    if(!rst_n)begin
      state<=IDLE;busy<=0;done<=0;screen_x<=0;screen_y<=0;
      inverse_z<=0;vx<=0;vy<=0;vz<=1;fault<=0;
      rotated_world_x<=0;rotated_world_y<=0;rotated_world_z<=0;
      wx_r<=0;wz_r<=0;wy_r<=0;sine_r<=0;cosine_r<=0;shadow_r<=0;
      xcos_r<=0;zsin_r<=0;zcos_r<=0;xsin_r<=0;
      rx_rot_r<=0;rz_rot_r<=0;
    end else begin
      done<=0;
      case(state)
        IDLE:if(start && !busy)begin
          wx_r<=world_x;wz_r<=world_z;wy_r<=world_y;
          sine_r<=sine;cosine_r<=cosine;shadow_r<=is_shadow;
          busy<=1;fault<=0;state<=ROT_PRODUCT;
        end
        ROT_PRODUCT:begin
          xcos_r<=$signed(wx_r)*$signed(cosine_r);
          zsin_r<=$signed(wz_r)*$signed(sine_r);
          zcos_r<=$signed(wz_r)*$signed(cosine_r);
          xsin_r<=$signed(wx_r)*$signed(sine_r);
          state<=ROT_SUM;
        end
        ROT_SUM:begin
          rx_rot_r<=($signed(xcos_r)+$signed(zsin_r)) >>> 8;
          rz_rot_r<=($signed(zcos_r)-$signed(xsin_r)) >>> 8;
          state<=ROT_LOAD;
        end
        ROT_LOAD:begin
          rotated_world_x<=rx_rot_r[11:0];
          rotated_world_y<=wy_r;
          rotated_world_z<=rz_rot_r[11:0];
          vx<=rx_project;
          vy<=shadow_r ? -16'sd280 : $signed(wy_r);
          vz<=z_project[15:0];
          if(z_project<=16'sd32)begin
            busy<=0;fault<=1;done<=1;state<=IDLE;
          end else state<=X_REQ;
        end
        X_REQ:state<=X_WAIT;
        X_WAIT:if(div_done)begin
          if(div_zero || div_q>32'd511)fault<=1;
          screen_x<=vx[15] ? 12'sd160-$signed(div_q[11:0]) : 12'sd160+$signed(div_q[11:0]);
          state<=Y_REQ;
        end
        Y_REQ:state<=Y_WAIT;
        Y_WAIT:if(div_done)begin
          if(div_zero || div_q>32'd511)fault<=1;
          screen_y<=vy[15] ? 12'sd100+$signed(div_q[11:0]) : 12'sd100-$signed(div_q[11:0]);
          state<=Z_REQ;
        end
        Z_REQ:state<=Z_WAIT;
        Z_WAIT:if(div_done)begin
          if(div_zero || div_q==0 || div_q>32'd4095)fault<=1;
          inverse_z<=div_q[11:0];
          busy<=0;done<=1;state<=IDLE;
        end
        default:begin fault<=1;state<=IDLE;busy<=0;end
      endcase
    end
  end
endmodule
