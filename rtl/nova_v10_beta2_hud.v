`timescale 1ns/1ps
// 5x7 HUD with exact pixel/sync alignment. A deliberately small HUD:
// no ROM image, no additional external RAM, no arithmetic DSPs. All counter
// values except FPS are hexadecimal, explicitly labelled in README.
// The base scanout is delayed 2 pixel clocks from the supplied x/y; the
// x_aligned/y_aligned registers track that delay. One extra registered
// output clock is added to the video AND the sync signals together.
module nova_v10_beta2_hud(
  input wire clk,rst_n,enabled,
  input wire [10:0] x,input wire [9:0] y,
  input wire de_in,hs_in,vs_in,
  input wire [7:0] r_in,g_in,b_in,
  input wire [7:0] render_fps,present_fps,
  input wire [31:0] simd_groups,last_render_cycles,
  input wire [31:0] last_depth_writes,last_shadow_writes,missed_deadlines,
  input wire fault,
  output reg de_out,hs_out,vs_out,
  output reg [7:0] r_out,g_out,b_out
);
  reg [10:0] x_pipe,x_aligned;
  reg [9:0] y_pipe,y_aligned;
  always @(posedge clk)begin
    if(!rst_n)begin x_pipe<=0;x_aligned<=0;y_pipe<=0;y_aligned<=0;end
    else begin
      x_pipe<=x;x_aligned<=x_pipe;
      y_pipe<=y;y_aligned<=y_pipe;
    end
  end
  function [7:0] hex_digit;
    input [3:0] value;
    begin hex_digit=value<4'd10 ? 8'h30+{4'b0,value} : 8'h41+{4'b0,(value-4'd10)}; end
  endfunction
  // Decimal two-digit FPS readout. Counts above 99 are visibly capped at 99.
  function [3:0] dec_tens;
    input [7:0] count;
    begin
      if(count>=8'd90)dec_tens=9;
      else if(count>=8'd80)dec_tens=8;
      else if(count>=8'd70)dec_tens=7;
      else if(count>=8'd60)dec_tens=6;
      else if(count>=8'd50)dec_tens=5;
      else if(count>=8'd40)dec_tens=4;
      else if(count>=8'd30)dec_tens=3;
      else if(count>=8'd20)dec_tens=2;
      else if(count>=8'd10)dec_tens=1;
      else dec_tens=0;
    end
  endfunction
  function [3:0] dec_digit;
    input [7:0] count;
    input tens;
    reg [3:0] t;
    reg [7:0] r;
    begin
      t=dec_tens(count);
      r=(count>=8'd100) ? 8'd99 : count;
      dec_digit=tens ? t : (r-({4'd0,t}<<3)-({4'd0,t}<<1));
    end
  endfunction
  function [4:0] glyph_row;
    input [7:0] ch;
    input [2:0] gy;
    begin
      glyph_row=5'b00000;
      case(ch)
        8'h30:begin
          case(gy)
            3'd0:glyph_row=5'b01110;
            3'd1:glyph_row=5'b10001;
            3'd2:glyph_row=5'b10011;
            3'd3:glyph_row=5'b10101;
            3'd4:glyph_row=5'b11001;
            3'd5:glyph_row=5'b10001;
            3'd6:glyph_row=5'b01110;
            default:glyph_row=0;
          endcase
        end
        8'h31:begin
          case(gy)
            3'd0:glyph_row=5'b00100;
            3'd1:glyph_row=5'b01100;
            3'd2:glyph_row=5'b00100;
            3'd3:glyph_row=5'b00100;
            3'd4:glyph_row=5'b00100;
            3'd5:glyph_row=5'b00100;
            3'd6:glyph_row=5'b01110;
            default:glyph_row=0;
          endcase
        end
        8'h32:begin
          case(gy)
            3'd0:glyph_row=5'b01110;
            3'd1:glyph_row=5'b10001;
            3'd2:glyph_row=5'b00001;
            3'd3:glyph_row=5'b00010;
            3'd4:glyph_row=5'b00100;
            3'd5:glyph_row=5'b01000;
            3'd6:glyph_row=5'b11111;
            default:glyph_row=0;
          endcase
        end
        8'h33:begin
          case(gy)
            3'd0:glyph_row=5'b11110;
            3'd1:glyph_row=5'b00001;
            3'd2:glyph_row=5'b00001;
            3'd3:glyph_row=5'b01110;
            3'd4:glyph_row=5'b00001;
            3'd5:glyph_row=5'b00001;
            3'd6:glyph_row=5'b11110;
            default:glyph_row=0;
          endcase
        end
        8'h34:begin
          case(gy)
            3'd0:glyph_row=5'b00010;
            3'd1:glyph_row=5'b00110;
            3'd2:glyph_row=5'b01010;
            3'd3:glyph_row=5'b10010;
            3'd4:glyph_row=5'b11111;
            3'd5:glyph_row=5'b00010;
            3'd6:glyph_row=5'b00010;
            default:glyph_row=0;
          endcase
        end
        8'h35:begin
          case(gy)
            3'd0:glyph_row=5'b11111;
            3'd1:glyph_row=5'b10000;
            3'd2:glyph_row=5'b10000;
            3'd3:glyph_row=5'b11110;
            3'd4:glyph_row=5'b00001;
            3'd5:glyph_row=5'b00001;
            3'd6:glyph_row=5'b11110;
            default:glyph_row=0;
          endcase
        end
        8'h36:begin
          case(gy)
            3'd0:glyph_row=5'b01110;
            3'd1:glyph_row=5'b10000;
            3'd2:glyph_row=5'b10000;
            3'd3:glyph_row=5'b11110;
            3'd4:glyph_row=5'b10001;
            3'd5:glyph_row=5'b10001;
            3'd6:glyph_row=5'b01110;
            default:glyph_row=0;
          endcase
        end
        8'h37:begin
          case(gy)
            3'd0:glyph_row=5'b11111;
            3'd1:glyph_row=5'b00001;
            3'd2:glyph_row=5'b00010;
            3'd3:glyph_row=5'b00100;
            3'd4:glyph_row=5'b01000;
            3'd5:glyph_row=5'b01000;
            3'd6:glyph_row=5'b01000;
            default:glyph_row=0;
          endcase
        end
        8'h38:begin
          case(gy)
            3'd0:glyph_row=5'b01110;
            3'd1:glyph_row=5'b10001;
            3'd2:glyph_row=5'b10001;
            3'd3:glyph_row=5'b01110;
            3'd4:glyph_row=5'b10001;
            3'd5:glyph_row=5'b10001;
            3'd6:glyph_row=5'b01110;
            default:glyph_row=0;
          endcase
        end
        8'h39:begin
          case(gy)
            3'd0:glyph_row=5'b01110;
            3'd1:glyph_row=5'b10001;
            3'd2:glyph_row=5'b10001;
            3'd3:glyph_row=5'b01111;
            3'd4:glyph_row=5'b00001;
            3'd5:glyph_row=5'b00001;
            3'd6:glyph_row=5'b01110;
            default:glyph_row=0;
          endcase
        end
        8'h41:begin
          case(gy)
            3'd0:glyph_row=5'b01110;
            3'd1:glyph_row=5'b10001;
            3'd2:glyph_row=5'b10001;
            3'd3:glyph_row=5'b11111;
            3'd4:glyph_row=5'b10001;
            3'd5:glyph_row=5'b10001;
            3'd6:glyph_row=5'b10001;
            default:glyph_row=0;
          endcase
        end
        8'h42:begin
          case(gy)
            3'd0:glyph_row=5'b11110;
            3'd1:glyph_row=5'b10001;
            3'd2:glyph_row=5'b10001;
            3'd3:glyph_row=5'b11110;
            3'd4:glyph_row=5'b10001;
            3'd5:glyph_row=5'b10001;
            3'd6:glyph_row=5'b11110;
            default:glyph_row=0;
          endcase
        end
        8'h43:begin
          case(gy)
            3'd0:glyph_row=5'b01111;
            3'd1:glyph_row=5'b10000;
            3'd2:glyph_row=5'b10000;
            3'd3:glyph_row=5'b10000;
            3'd4:glyph_row=5'b10000;
            3'd5:glyph_row=5'b10000;
            3'd6:glyph_row=5'b01111;
            default:glyph_row=0;
          endcase
        end
        8'h44:begin
          case(gy)
            3'd0:glyph_row=5'b11110;
            3'd1:glyph_row=5'b10001;
            3'd2:glyph_row=5'b10001;
            3'd3:glyph_row=5'b10001;
            3'd4:glyph_row=5'b10001;
            3'd5:glyph_row=5'b10001;
            3'd6:glyph_row=5'b11110;
            default:glyph_row=0;
          endcase
        end
        8'h45:begin
          case(gy)
            3'd0:glyph_row=5'b11111;
            3'd1:glyph_row=5'b10000;
            3'd2:glyph_row=5'b10000;
            3'd3:glyph_row=5'b11110;
            3'd4:glyph_row=5'b10000;
            3'd5:glyph_row=5'b10000;
            3'd6:glyph_row=5'b11111;
            default:glyph_row=0;
          endcase
        end
        8'h46:begin
          case(gy)
            3'd0:glyph_row=5'b11111;
            3'd1:glyph_row=5'b10000;
            3'd2:glyph_row=5'b10000;
            3'd3:glyph_row=5'b11110;
            3'd4:glyph_row=5'b10000;
            3'd5:glyph_row=5'b10000;
            3'd6:glyph_row=5'b10000;
            default:glyph_row=0;
          endcase
        end
        8'h47:begin
          case(gy)
            3'd0:glyph_row=5'b01111;
            3'd1:glyph_row=5'b10000;
            3'd2:glyph_row=5'b10000;
            3'd3:glyph_row=5'b10111;
            3'd4:glyph_row=5'b10001;
            3'd5:glyph_row=5'b10001;
            3'd6:glyph_row=5'b01111;
            default:glyph_row=0;
          endcase
        end
        8'h48:begin
          case(gy)
            3'd0:glyph_row=5'b10001;
            3'd1:glyph_row=5'b10001;
            3'd2:glyph_row=5'b10001;
            3'd3:glyph_row=5'b11111;
            3'd4:glyph_row=5'b10001;
            3'd5:glyph_row=5'b10001;
            3'd6:glyph_row=5'b10001;
            default:glyph_row=0;
          endcase
        end
        8'h49:begin
          case(gy)
            3'd0:glyph_row=5'b01110;
            3'd1:glyph_row=5'b00100;
            3'd2:glyph_row=5'b00100;
            3'd3:glyph_row=5'b00100;
            3'd4:glyph_row=5'b00100;
            3'd5:glyph_row=5'b00100;
            3'd6:glyph_row=5'b01110;
            default:glyph_row=0;
          endcase
        end
        8'h4c:begin
          case(gy)
            3'd0:glyph_row=5'b10000;
            3'd1:glyph_row=5'b10000;
            3'd2:glyph_row=5'b10000;
            3'd3:glyph_row=5'b10000;
            3'd4:glyph_row=5'b10000;
            3'd5:glyph_row=5'b10000;
            3'd6:glyph_row=5'b11111;
            default:glyph_row=0;
          endcase
        end
        8'h4e:begin
          case(gy)
            3'd0:glyph_row=5'b10001;
            3'd1:glyph_row=5'b11001;
            3'd2:glyph_row=5'b10101;
            3'd3:glyph_row=5'b10011;
            3'd4:glyph_row=5'b10001;
            3'd5:glyph_row=5'b10001;
            3'd6:glyph_row=5'b10001;
            default:glyph_row=0;
          endcase
        end
        8'h4f:begin
          case(gy)
            3'd0:glyph_row=5'b01110;
            3'd1:glyph_row=5'b10001;
            3'd2:glyph_row=5'b10001;
            3'd3:glyph_row=5'b10001;
            3'd4:glyph_row=5'b10001;
            3'd5:glyph_row=5'b10001;
            3'd6:glyph_row=5'b01110;
            default:glyph_row=0;
          endcase
        end
        8'h50:begin
          case(gy)
            3'd0:glyph_row=5'b11110;
            3'd1:glyph_row=5'b10001;
            3'd2:glyph_row=5'b10001;
            3'd3:glyph_row=5'b11110;
            3'd4:glyph_row=5'b10000;
            3'd5:glyph_row=5'b10000;
            3'd6:glyph_row=5'b10000;
            default:glyph_row=0;
          endcase
        end
        8'h52:begin
          case(gy)
            3'd0:glyph_row=5'b11110;
            3'd1:glyph_row=5'b10001;
            3'd2:glyph_row=5'b10001;
            3'd3:glyph_row=5'b11110;
            3'd4:glyph_row=5'b10100;
            3'd5:glyph_row=5'b10010;
            3'd6:glyph_row=5'b10001;
            default:glyph_row=0;
          endcase
        end
        8'h53:begin
          case(gy)
            3'd0:glyph_row=5'b01111;
            3'd1:glyph_row=5'b10000;
            3'd2:glyph_row=5'b10000;
            3'd3:glyph_row=5'b01110;
            3'd4:glyph_row=5'b00001;
            3'd5:glyph_row=5'b00001;
            3'd6:glyph_row=5'b11110;
            default:glyph_row=0;
          endcase
        end
        8'h54:begin
          case(gy)
            3'd0:glyph_row=5'b11111;
            3'd1:glyph_row=5'b00100;
            3'd2:glyph_row=5'b00100;
            3'd3:glyph_row=5'b00100;
            3'd4:glyph_row=5'b00100;
            3'd5:glyph_row=5'b00100;
            3'd6:glyph_row=5'b00100;
            default:glyph_row=0;
          endcase
        end
        8'h55:begin
          case(gy)
            3'd0:glyph_row=5'b10001;
            3'd1:glyph_row=5'b10001;
            3'd2:glyph_row=5'b10001;
            3'd3:glyph_row=5'b10001;
            3'd4:glyph_row=5'b10001;
            3'd5:glyph_row=5'b10001;
            3'd6:glyph_row=5'b01110;
            default:glyph_row=0;
          endcase
        end
        8'h56:begin
          case(gy)
            3'd0:glyph_row=5'b10001;
            3'd1:glyph_row=5'b10001;
            3'd2:glyph_row=5'b10001;
            3'd3:glyph_row=5'b10001;
            3'd4:glyph_row=5'b10001;
            3'd5:glyph_row=5'b01010;
            3'd6:glyph_row=5'b00100;
            default:glyph_row=0;
          endcase
        end
        8'h59:begin
          case(gy)
            3'd0:glyph_row=5'b10001;
            3'd1:glyph_row=5'b10001;
            3'd2:glyph_row=5'b01010;
            3'd3:glyph_row=5'b00100;
            3'd4:glyph_row=5'b00100;
            3'd5:glyph_row=5'b00100;
            3'd6:glyph_row=5'b00100;
            default:glyph_row=0;
          endcase
        end
        8'h5a:begin
          case(gy)
            3'd0:glyph_row=5'b11111;
            3'd1:glyph_row=5'b00001;
            3'd2:glyph_row=5'b00010;
            3'd3:glyph_row=5'b00100;
            3'd4:glyph_row=5'b01000;
            3'd5:glyph_row=5'b10000;
            3'd6:glyph_row=5'b11111;
            default:glyph_row=0;
          endcase
        end
        8'h3a:begin
          case(gy)
            3'd0:glyph_row=5'b00000;
            3'd1:glyph_row=5'b00100;
            3'd2:glyph_row=5'b00100;
            3'd3:glyph_row=5'b00000;
            3'd4:glyph_row=5'b00100;
            3'd5:glyph_row=5'b00100;
            3'd6:glyph_row=5'b00000;
            default:glyph_row=0;
          endcase
        end
        default:glyph_row=0;
      endcase
    end
  endfunction
  wire panel=enabled && de_in && x_aligned>=11'd16 && x_aligned<11'd416 &&
      y_aligned>=10'd16 && y_aligned<10'd112;
  wire [10:0] lx=x_aligned-11'd16;
  wire [9:0] ly=y_aligned-10'd16;
  wire [4:0] char_col=lx[8:4];
  wire [2:0] char_row=ly[6:4];
  wire [2:0] px=lx[3:1];
  wire [2:0] py=ly[3:1];
  reg [7:0] glyph_char;
  always @* begin
    glyph_char=8'h20;
    case(char_row)
      3'd0:case(char_col)
        5'd0:glyph_char=8'h4e;
        5'd1:glyph_char=8'h4f;
        5'd2:glyph_char=8'h56;
        5'd3:glyph_char=8'h41;
        5'd5:glyph_char=8'h47;
        5'd6:glyph_char=8'h50;
        5'd7:glyph_char=8'h55;
        5'd9:glyph_char=8'h42;
        5'd10:glyph_char=8'h45;
        5'd11:glyph_char=8'h54;
        5'd12:glyph_char=8'h41;
        5'd13:glyph_char=8'h32;
        5'd15:glyph_char=8'h52;
        5'd16:glyph_char=8'h54;
        default:glyph_char=8'h20;
      endcase
      3'd1:case(char_col)
        5'd0:glyph_char=8'h46;
        5'd1:glyph_char=8'h50;
        5'd2:glyph_char=8'h53;
        5'd4:glyph_char=8'h50;
        5'd5:glyph_char=8'h3a;
        5'd6:glyph_char=(dec_digit(present_fps,1'b1)+8'h30);
        5'd7:glyph_char=(dec_digit(present_fps,1'b0)+8'h30);
        5'd9:glyph_char=8'h52;
        5'd10:glyph_char=8'h3a;
        5'd11:glyph_char=(dec_digit(render_fps,1'b1)+8'h30);
        5'd12:glyph_char=(dec_digit(render_fps,1'b0)+8'h30);
        default:glyph_char=8'h20;
      endcase
      3'd2:case(char_col)
        5'd0:glyph_char=8'h4e;
        5'd1:glyph_char=8'h45;
        5'd2:glyph_char=8'h4f;
        5'd3:glyph_char=8'h4e;
        5'd5:glyph_char=8'h31;
        5'd6:glyph_char=8'h32;
        5'd7:glyph_char=8'h38;
        5'd9:glyph_char=8'h47;
        5'd10:glyph_char=8'h3a;
        5'd11:glyph_char=hex_digit(simd_groups[12+:4]);
        5'd12:glyph_char=hex_digit(simd_groups[8+:4]);
        5'd13:glyph_char=hex_digit(simd_groups[4+:4]);
        5'd14:glyph_char=hex_digit(simd_groups[0+:4]);
        default:glyph_char=8'h20;
      endcase
      3'd3:case(char_col)
        5'd0:glyph_char=8'h43;
        5'd1:glyph_char=8'h59;
        5'd2:glyph_char=8'h43;
        5'd3:glyph_char=8'h3a;
        5'd4:glyph_char=hex_digit(last_render_cycles[20+:4]);
        5'd5:glyph_char=hex_digit(last_render_cycles[16+:4]);
        5'd6:glyph_char=hex_digit(last_render_cycles[12+:4]);
        5'd7:glyph_char=hex_digit(last_render_cycles[8+:4]);
        5'd8:glyph_char=hex_digit(last_render_cycles[4+:4]);
        5'd9:glyph_char=hex_digit(last_render_cycles[0+:4]);
        5'd11:glyph_char=8'h5a;
        5'd12:glyph_char=8'h3a;
        5'd13:glyph_char=hex_digit(last_depth_writes[12+:4]);
        5'd14:glyph_char=hex_digit(last_depth_writes[8+:4]);
        5'd15:glyph_char=hex_digit(last_depth_writes[4+:4]);
        5'd16:glyph_char=hex_digit(last_depth_writes[0+:4]);
        default:glyph_char=8'h20;
      endcase
      3'd4:case(char_col)
        5'd0:glyph_char=8'h52;
        5'd1:glyph_char=8'h54;
        5'd2:glyph_char=8'h3a;
        5'd3:glyph_char=hex_digit(last_shadow_writes[12+:4]);
        5'd4:glyph_char=hex_digit(last_shadow_writes[8+:4]);
        5'd5:glyph_char=hex_digit(last_shadow_writes[4+:4]);
        5'd6:glyph_char=hex_digit(last_shadow_writes[0+:4]);
        5'd8:glyph_char=8'h45;
        5'd9:glyph_char=8'h3a;
        5'd10:glyph_char=(fault ? 8'h31 : 8'h30);
        default:glyph_char=8'h20;
      endcase
      3'd5:case(char_col)
        5'd0:glyph_char=8'h44;
        5'd1:glyph_char=8'h45;
        5'd2:glyph_char=8'h41;
        5'd3:glyph_char=8'h44;
        5'd4:glyph_char=8'h3a;
        5'd5:glyph_char=hex_digit(missed_deadlines[12+:4]);
        5'd6:glyph_char=hex_digit(missed_deadlines[8+:4]);
        5'd7:glyph_char=hex_digit(missed_deadlines[4+:4]);
        5'd8:glyph_char=hex_digit(missed_deadlines[0+:4]);
        default:glyph_char=8'h20;
      endcase
      default:glyph_char=8'h20;
    endcase
  end
  // TIMING FIX: stage 1 registers character selection and the *same* pixel
  // sample. Stage 2 maps registered glyph to RGB. Breaking the previous
  // last_render_cycles -> hex -> character MUX -> glyph ROM -> RGB chain.
  // Video clock, data enable, sync, raw RGB, panel and fault all travel
  // together so there is NO overlay/sync phase mismatch.
  reg [7:0] glyph_char_q;
  reg [2:0] px_q,py_q;
  reg panel_q,fault_q;
  reg de_q,hs_q,vs_q;
  reg [7:0] r_q,g_q,b_q;
  always @(posedge clk) begin
    if(!rst_n) begin
      glyph_char_q<=8'h20;
      px_q<=0;py_q<=0;
      panel_q<=0;fault_q<=0;
      de_q<=0;hs_q<=0;vs_q<=0;
      r_q<=0;g_q<=0;b_q<=0;
    end else begin
      glyph_char_q<=glyph_char;
      px_q<=px;py_q<=py;
      panel_q<=panel;fault_q<=fault;
      de_q<=de_in;hs_q<=hs_in;vs_q<=vs_in;
      r_q<=r_in;g_q<=g_in;b_q<=b_in;
    end
  end
  wire [4:0] mask=glyph_row(glyph_char_q,py_q);
  wire fg=panel_q && px_q<3'd5 && py_q<3'd7 && mask[4-px_q];
  always @(posedge clk) begin
    if(!rst_n) begin
      de_out<=0;hs_out<=0;vs_out<=0;
      r_out<=0;g_out<=0;b_out<=0;
    end else begin
      // One additional full pixel-clock latency versus original HUD.
      // The three syncs and RGB incur the SAME latency.
      de_out<=de_q;hs_out<=hs_q;vs_out<=vs_q;
      if(fg) begin
        if(fault_q) begin r_out<=8'hff;g_out<=8'h68;b_out<=8'h48;end
        else begin r_out<=8'h70;g_out<=8'hff;b_out<=8'hc8;end
      end else if(panel_q) begin
        r_out<=8'h08;g_out<=8'h12;b_out<=8'h22;
      end else begin r_out<=r_q;g_out<=g_q;b_out<=b_q;end
    end
  end
endmodule
