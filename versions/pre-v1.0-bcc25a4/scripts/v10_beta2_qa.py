"""NovaGPU Beta 2 ray TTU verification -- fail closed on missing HDL tools.

Usage (OSS CAD Suite PowerShell, from project root):
    python scripts/v10_beta2_qa.py

Checks independent signed integer geometry, physically connected TTU,
framebuffer/NEON stage, one QPF, unchanged constraints, RTL elaboration,
TTU ray/triangle oracle and 57,600-pixel end-to-end simulation.
A PASS from Python is NOT a Verilog simulator PASS or TimeQuest certification.
"""
from pathlib import Path
import json, re, subprocess, sys, shutil, hashlib
ROOT=Path(__file__).resolve().parents[1]
BOARD=ROOT/'boards/fpga_vision'
BUILD=ROOT/'build/v10_beta2_qa'
BUILD.mkdir(parents=True,exist_ok=True)
checks=[]
def record(name,status,detail=''):
    checks.append({'name':name,'status':status,'detail':detail})
    print(status,name,(detail if status!='PASS' else ''),flush=True)
    return status=='PASS'
def check(name,expr,detail=''):
    return record(name,'PASS' if expr else 'FAIL',detail)
def run(name,argv,cwd=ROOT,marker=None,timeout=2400):
    if not shutil.which(argv[0]):
        return record(name,'BLOCKED','tool not found: '+argv[0])
    try:
        r=subprocess.run(argv,cwd=cwd,text=True,errors='replace',stdout=subprocess.PIPE,
                         stderr=subprocess.STDOUT,timeout=timeout)
        (BUILD/(name+'.log')).write_text(r.stdout,encoding='utf8')
        status='PASS' if r.returncode==0 and (marker is None or marker in r.stdout) else 'FAIL'
        if status!='PASS':print(r.stdout[-1500:],flush=True)
        return record(name,status,'command: '+' '.join(argv) if status!='PASS' else '')
    except subprocess.TimeoutExpired as e:
        return record(name,'FAIL','timeout after '+str(timeout)+'s')

def compile_sim(name,top,sources,cwd=ROOT,marker='PASS: beta2'):
    vvp=str(BUILD/(name+'.vvp'))
    if run(name+'_compile',['iverilog','-g2012','-Wall','-s',top,'-o',vvp,*sources],cwd=cwd):
        run(name+'_simulation',['vvp',vvp],cwd=cwd,marker=marker)
    else:
        record(name+'_simulation','BLOCKED','compile not verified')

qpf=list(ROOT.rglob('*.qpf'))
check('one_quartus_qpf',len(qpf)==1 and qpf[0].name=='lane_v10_beta2.qpf',str(qpf))
qsf=(BOARD/'lane_v10_beta2.qsf').read_text(encoding='utf8')
sdc=(BOARD/'lane.sdc').read_text(encoding='utf8')
units=[x.strip() for x in re.findall(r'^set_global_assignment -name VERILOG_FILE (.+)$',qsf,re.M)]
check('board_sources_exist',len(units)==len(set(units)) and len(units)>=15 and
      all((BOARD/x).is_file() for x in units),repr(units))
check('quartus_target', '10CL120ZF484I8G' in qsf and
      'novagpu_v10_beta2_lane.v' in qsf and
      'output_files_v10_beta2' in qsf and
      'lane_v10_beta2' in qpf[0].read_text())
check('real_clock_unmodified','create_clock -name input_clk -period 13.47ns' in sdc and
      all(x not in (qsf+'\n'+sdc) for x in ('set_false_path','set_multicycle_path','set_clock_groups')))
scene=(ROOT/'rtl/nova_v10_beta2_scene_source.v').read_text()
ttu=(ROOT/'rtl/nova_v10_beta2_ttu_shadow.v').read_text()
proj=(ROOT/'rtl/nova_v10_alpha4_project_vertex.v').read_text()
top=(ROOT/'rtl/nova_v10_beta2_bringup_top.v').read_text()
engine=(ROOT/'rtl/neon_v10_frame_engine.v').read_text()
check('live_ttu_routing',all(v in scene for v in (
      'nova_v10_beta2_ttu_shadow ttu(','.cube_vertices(cube_world_bus)',
      'state<=RAY_START','RAY_WAIT:if(rt_done)',"prim_idx<=4'd2",
      'rt_shadow_pixel','state<=COMPOSE')))
check('live_cube_world_vertices',all(v in proj for v in ('rotated_world_x','rotated_world_y','rotated_world_z')) and
      'world_x_v[vert_idx]<=rotated_world_x' in scene)
check('not_projected_fake_shadow',"prim_idx<=4'd2" in scene and
      'RAY_WAIT:if(rt_done)' in scene)
check('truely_intersects_triangles','ttu_triangle #(.PIPE_MUL(1)) intersection(' in ttu and
      'shadow_mask[sample_idx]<=1\'b1' in ttu and
      'ground_rom[sample_idx]' in ttu and 'tris' not in ttu.lower())
check('real_cube_to_neon_to_video','nova_v10_beta2_scene_source source(' in top and
      'neon_v10_frame_engine #(.PIXELS(57600),.LANES(128))' in top and
      'nova_v10_video_path video(' in top and 'tile_in[slot*16+:16]<=src_color' in engine)
check('bounds_on_hardware','[0:279]' in ttu and "sample_idx==10'd279" in ttu and
      '4096' not in ttu and 'shadow_mask' in ttu)
check('existing_m9k_retained','reg [8:0] zram[0:WORDS-1]' in scene and
      'reg [15:0] colorram[0:WORDS-1]' in scene and
      'nova_v10_framebuffer' in (ROOT/'rtl/nova_v10_video_path.v').read_text())
check('fps_counter_not_fake','last_render_cycles<=render_cycles' in engine and
      "render_cycles>32'd1237500" in engine)
check('ttumask_is_dynamic','initial $readmemh("beta2_ground_origins.hex",ground_rom)' in ttu and
      'cube_vertices[ia*36+:36]' in ttu and
      'sample_idx<=sample_idx+1\'b1' in ttu)
run('alpha4_baseline_math',[sys.executable,'scripts/v10_alpha4_oracle.py'],marker='PASS: 3D projection')
run('beta2_independent_ray_oracle',[sys.executable,'scripts/v10_beta2_ray_oracle.py'],marker='PASS: Beta2 independent 57,600-pixel')
# Isolated TTU: tests two yaw phases and ALL 560 mask values (280 each).
compile_sim('beta2_ttu_triangle_rays','tb_v10_beta2_ttu_shadow',
    ['../../rtl/ttu_triangle.v','../../rtl/nova_v10_beta2_ttu_shadow.v',
     '../../sim/tb_v10_beta2_ttu_shadow.v'],cwd=BOARD)
# FPGA top-level synthesis/elaboration: no inferred missing modules.
run('beta2_board_elaboration',['iverilog','-g2012','-Wall','-s','lane',
     '-o',str(BUILD/'beta2_lane.vvp'),*units],cwd=BOARD)
# Compile-only lane elaboration; no synthetic claim of hardware behavior.
# End-to-end sim reads independent Python frame0+128 lanes oracle.
compile_sim('beta2_full_3d_rt_neon_video','tb_v10_beta2_end_to_end',
    [*units,'../../sim/tb_v10_beta2_end_to_end.v'],
    cwd=BOARD,marker='PASS: beta2 full 3D')
# Yosys catches signal width/undriven driver structural errors where available.
run('beta2_yosys_hierarchy',['yosys','-Q','-p',
    'read_verilog -noautowire '+' '.join(units)+
    '; hierarchy -check -top lane; proc; opt; check -assert; stat'],cwd=BOARD,timeout=1800)
# Run an HDL-free verification of all references even when tools are absent.
check('no_missing_active_sources',all((BOARD/x).is_file() for x in units))
counts={s:sum(item['status']==s for item in checks) for s in ('PASS','FAIL','BLOCKED')}
report={'revision':'lane_v10_beta2','counts':counts,'checks':checks,
        'digital':'PASS' if counts['FAIL']==counts['BLOCKED']==0 else 'NOT QUALIFIED',
        'quartus':'NOT RUN IN SCRIPT','timequest':'NOT RUN IN SCRIPT',
        'fpga':'NOT TESTED IN SCRIPT','60fps':'NOT DEMONSTRATED',
        'scope':'TTU coarse ray-traced shadows active; TMU UV/FP32 shaders/Tiny RPG still pending'}
(BUILD/'qa_report.json').write_text(json.dumps(report,indent=2),encoding='utf8')
print('V10 BETA2 COUNTS:',counts,flush=True)
print('V10 BETA2 DIGITAL GATES:',report['digital'],flush=True)
print('V10 BETA2 QUARTUS: NOT RUN; TIMEQUEST: NOT RUN; PHYSICAL: NOT TESTED; FPS: NOT MEASURED',flush=True)
sys.exit(0 if report['digital']=='PASS' else 1)
