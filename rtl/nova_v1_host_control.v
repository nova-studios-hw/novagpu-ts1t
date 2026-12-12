`timescale 1ns/1ps
// NovaGPU v1.0 unified register-file control plane.
// Native 32-bit MMIO behind a vendor PCIe->AXI4-Lite endpoint OR a lab host.
// Only ONE pending command. Staging registers are locked until acceptance.
// Commands: 0 BEGIN,1 TRIANGLE,2 END,3 SCAN,4 TEXEL,
//           5 RT_CLEAR,6 RT_LOAD,7 RT_RAY.
// This module is a control plane, NOT the electrical PCIe endpoint.
module nova_v1_host_control (
 input wire clk,rst_n,
 input wire mm_valid,output wire mm_ready,input wire mm_write,
 input wire [11:0] mm_addr,input wire [31:0] mm_wdata,input wire [3:0] mm_wstrb,
 output reg mm_rsp_valid,input wire mm_rsp_ready,
 output reg [31:0] mm_rsp_data,output reg mm_rsp_error,
 output wire frame_begin_valid,input wire frame_begin_ready,
 output wire triangle_valid,input wire triangle_ready,
 output wire [511:0] mvp_matrix,output wire [287:0] xyz_fp32,
 output wire [191:0] uv_q16,output wire [15:0] triangle_color,
 output wire frame_end_valid,input wire frame_end_ready,
 input wire frame_done_valid,input wire frame_done_ok,
 output wire scan_start_valid,input wire scan_start_ready,
 output wire tex_valid,input wire tex_ready,
 output reg [3:0] tex_u,tex_v,output reg [15:0] tex_rgb565,
 output wire rt_clear_valid,input wire rt_clear_ready,
 output wire rt_load_valid,input wire rt_load_ready,
 output wire [2:0] rt_load_index,output wire [143:0] rt_vertices,
 output wire rt_ray_valid,input wire rt_ray_ready,
 output wire signed [15:0] rt_ox,rt_oy,rt_oz,rt_dx,rt_dy,rt_dz,
 output wire [15:0] rt_max_t,
 input wire rt_rsp_valid,input wire rt_hit,input wire [2:0] rt_hit_index,
 input wire [63:0] rt_t_num,rt_t_den,input wire rt_error,
 output reg [1:0] video_port,
 output reg mpe_enable,output reg mpe_invalidate,
 output reg neon_enable,cull_enable,shadow_enable,shadow_hit,
 output wire material_ground,
 output reg [4:0] neon_red_bias,neon_blue_bias,
 output reg [5:0] neon_green_bias,
 input wire pipeline_error,input wire [31:0] frames_rendered,
 input wire [31:0] vga_underflows,
 input wire [31:0] fragments_passed,input wire [31:0] confirmed_writes,
 input wire [31:0] mpe_hits,
 output wire irq
);
 reg [31:0] stage[0:31];
 reg [31:0] raywords[0:8];
 reg [2:0] pending_op;
 reg pending;
 reg irq_pending,frame_done_latched,frame_ok_latched,ray_done_latched;
 reg rt_hit_latched,rt_error_latched;
 reg [2:0] rt_index_latched;
 reg [63:0] rt_num_latched,rt_den_latched;
 reg [31:0] submitted,accepted;
 integer i,b;
 reg [31:0] tmp;
 function [31:0] merge_bytes;
  input [31:0] previous,new_word;
  input [3:0] strobes;
  integer j;
  begin
   merge_bytes=previous;
   for(j=0;j<4;j=j+1)if(strobes[j])
    merge_bytes[8*j+:8]=new_word[8*j+:8];
  end
 endfunction
 assign mm_ready=rst_n&&!mm_rsp_valid;
 assign irq=irq_pending;
 assign frame_begin_valid=pending&&pending_op==0;
 assign triangle_valid=pending&&pending_op==1;
 assign frame_end_valid=pending&&pending_op==2;
 assign scan_start_valid=pending&&pending_op==3;
 assign tex_valid=pending&&pending_op==4;
 assign rt_clear_valid=pending&&pending_op==5;
 assign rt_load_valid=pending&&pending_op==6;
 assign rt_ray_valid=pending&&pending_op==7;
 wire pending_accepted=(frame_begin_valid&&frame_begin_ready)||
  (triangle_valid&&triangle_ready)||(frame_end_valid&&frame_end_ready)||
  (scan_start_valid&&scan_start_ready)||(tex_valid&&tex_ready)||
  (rt_clear_valid&&rt_clear_ready)||(rt_load_valid&&rt_load_ready)||
  (rt_ray_valid&&rt_ray_ready);
 genvar k;
 generate for(k=0;k<16;k=k+1)begin: matrix_words
  assign mvp_matrix[k*32+:32]=stage[k];
 end
 for(k=0;k<9;k=k+1)begin: xyz_words
  assign xyz_fp32[k*32+:32]=stage[k+16];
 end
 for(k=0;k<6;k=k+1)begin: uv_words
  assign uv_q16[k*32+:32]=stage[k+25];
 end endgenerate
 assign triangle_color=stage[31][15:0];
 assign material_ground=stage[31][16];
 assign rt_vertices={raywords[4][15:0],raywords[3],raywords[2],raywords[1],raywords[0]};
 assign rt_load_index=raywords[8][18:16];
 assign rt_ox=raywords[5][15:0];
 assign rt_oy=raywords[5][31:16];
 assign rt_oz=raywords[6][15:0];
 assign rt_dx=raywords[6][31:16];
 assign rt_dy=raywords[7][15:0];
 assign rt_dz=raywords[7][31:16];
 assign rt_max_t=raywords[8][15:0];
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin
   for(i=0;i<32;i=i+1)stage[i]<=0;
   for(i=0;i<9;i=i+1)raywords[i]<=0;
   pending<=0;pending_op<=0;irq_pending<=0;
   frame_done_latched<=0;frame_ok_latched<=0;ray_done_latched<=0;
   rt_hit_latched<=0;rt_error_latched<=0;rt_index_latched<=0;
   rt_num_latched<=0;rt_den_latched<=0;
   submitted<=0;accepted<=0;
   mm_rsp_valid<=0;mm_rsp_error<=0;mm_rsp_data<=0;
   tex_u<=0;tex_v<=0;tex_rgb565<=0;
   video_port<=0;mpe_enable<=0;mpe_invalidate<=0;
   neon_enable<=0;cull_enable<=0;shadow_enable<=0;shadow_hit<=0;neon_red_bias<=0;neon_blue_bias<=0;neon_green_bias<=0;
  end else begin
   mpe_invalidate<=0;
   if(mm_rsp_valid&&mm_rsp_ready)mm_rsp_valid<=0;
   if(pending_accepted)begin pending<=0;accepted<=accepted+1'b1;end
   if(frame_done_valid)begin
    frame_done_latched<=1;frame_ok_latched<=frame_done_ok;
    irq_pending<=1;
   end
   if(rt_rsp_valid)begin
    ray_done_latched<=1;irq_pending<=1;
    rt_hit_latched<=rt_hit;rt_error_latched<=rt_error;
    rt_index_latched<=rt_hit_index;
    rt_num_latched<=rt_t_num;rt_den_latched<=rt_t_den;
    shadow_hit<=rt_hit&&!rt_error;
   end
   if(mm_valid&&mm_ready)begin
    mm_rsp_valid<=1;mm_rsp_error<=0;mm_rsp_data<=0;
    if(mm_addr[1:0]!=0)mm_rsp_error<=1;
    else if(mm_addr>=12'h100&&mm_addr<=12'h17c)begin
     if(mm_write)begin
      if(pending)mm_rsp_error<=1;
      else stage[mm_addr[6:2]]<=merge_bytes(stage[mm_addr[6:2]],mm_wdata,mm_wstrb);
     end else mm_rsp_data<=stage[mm_addr[6:2]];
    end else if(mm_addr>=12'h200&&mm_addr<=12'h220)begin
     if(mm_write)begin
      if(pending)mm_rsp_error<=1;
      else raywords[mm_addr[5:2]]<=merge_bytes(raywords[mm_addr[5:2]],mm_wdata,mm_wstrb);
     end else mm_rsp_data<=raywords[mm_addr[5:2]];
    end else case(mm_addr)
     12'h000:if(mm_write)mm_rsp_error<=1;else mm_rsp_data<=32'h4e564731;
     12'h004:if(mm_write)mm_rsp_error<=1;else mm_rsp_data<=32'h00010000;
     12'h008:if(mm_write)mm_rsp_error<=1;
      else mm_rsp_data<={24'd0,pipeline_error,rt_error_latched,
       ray_done_latched,frame_ok_latched,frame_done_latched,
       irq_pending,pending,1'b1};
     12'h00c:begin
      if(mm_write)begin
       if(mm_wstrb!=4'hf||mm_wdata[31:3]!=0||pending)
        mm_rsp_error<=1;
       else begin
        pending_op<=mm_wdata[2:0];pending<=1;
        submitted<=submitted+1'b1;
       end
      end else mm_rsp_data<={29'd0,pending_op};
     end
     12'h010:if(mm_write)mm_rsp_error<=1;else mm_rsp_data<=submitted;
     12'h014:if(mm_write)mm_rsp_error<=1;else mm_rsp_data<=accepted;
     12'h018:if(mm_write)begin
       if(mm_wstrb[0]&&mm_wdata[0])irq_pending<=0;
       if(mm_wstrb[0]&&mm_wdata[1])frame_done_latched<=0;
       if(mm_wstrb[0]&&mm_wdata[2])ray_done_latched<=0;
      end else mm_rsp_data<={29'd0,ray_done_latched,
                              frame_done_latched,irq_pending};
     12'h040:begin
      if(mm_write)begin
       tmp=merge_bytes({28'd0,mpe_enable,1'b0,video_port},mm_wdata,mm_wstrb);
       video_port<=tmp[1:0];mpe_enable<=tmp[3];
       if(mm_wstrb[0]&&mm_wdata[4])mpe_invalidate<=1;
      end else mm_rsp_data<={28'd0,mpe_enable,1'b0,video_port};
     end
     12'h044:begin
      if(mm_write)begin
       tmp=merge_bytes({12'd0,shadow_enable,cull_enable,neon_enable,neon_green_bias,
                        neon_blue_bias,neon_red_bias,1'b0},mm_wdata,mm_wstrb);
       neon_enable<=tmp[17];cull_enable<=tmp[18];
       shadow_enable<=tmp[19];neon_green_bias<=tmp[16:11];
       neon_blue_bias<=tmp[10:6];neon_red_bias<=tmp[5:1];
      end else mm_rsp_data<={12'd0,shadow_enable,cull_enable,neon_enable,neon_green_bias,
                             neon_blue_bias,neon_red_bias,1'b0};
     end
     12'h048:begin
      if(mm_write)begin
       if(pending)mm_rsp_error<=1;
       else begin
        tmp=merge_bytes({8'd0,tex_rgb565,tex_v,tex_u},mm_wdata,mm_wstrb);
        tex_u<=tmp[3:0];tex_v<=tmp[7:4];tex_rgb565<=tmp[23:8];
       end
      end else mm_rsp_data<={8'd0,tex_rgb565,tex_v,tex_u};
     end
     12'h050:if(mm_write)mm_rsp_error<=1;
      else mm_rsp_data<={27'd0,rt_index_latched,rt_hit_latched,rt_error_latched};
     12'h054:if(mm_write)mm_rsp_error<=1;else mm_rsp_data<=rt_num_latched[31:0];
     12'h058:if(mm_write)mm_rsp_error<=1;else mm_rsp_data<=rt_num_latched[63:32];
     12'h05c:if(mm_write)mm_rsp_error<=1;else mm_rsp_data<=rt_den_latched[31:0];
     12'h060:if(mm_write)mm_rsp_error<=1;else mm_rsp_data<=rt_den_latched[63:32];
     12'h070:if(mm_write)mm_rsp_error<=1;else mm_rsp_data<=frames_rendered;
     12'h074:if(mm_write)mm_rsp_error<=1;else mm_rsp_data<=fragments_passed;
     12'h078:if(mm_write)mm_rsp_error<=1;else mm_rsp_data<=confirmed_writes;
     12'h07c:if(mm_write)mm_rsp_error<=1;else mm_rsp_data<=mpe_hits;
     12'h080:if(mm_write)mm_rsp_error<=1;else mm_rsp_data<=vga_underflows;
     default:mm_rsp_error<=1;
    endcase
   end
  end
 end
endmodule
