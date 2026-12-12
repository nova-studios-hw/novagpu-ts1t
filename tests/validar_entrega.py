"""Fail-closed digital qualification; never claim physical qualification."""
from pathlib import Path
import hashlib,re,sys
root=Path(__file__).resolve().parents[1]; out=root/'lab/output_files'; result=root/'resultados'
def require(ok,why):
    if not ok:raise SystemExit('NO CALIFICADO: '+why)
def read(p):
    require(p.is_file(),'falta '+str(p.relative_to(root)));return p.read_text(errors='replace')
sof=out/'lane.sof'
require(sof.is_file() and sof.stat().st_size>100000,'compilar lane.qpf primero (no hay SOF nuevo)')
digest=hashlib.sha256(sof.read_bytes()).hexdigest()
require(digest!='755c660b2f2509feb5106658ee51c1271636a0fa5c87640033f50ef0d019d26e','SOF de referencia')
rtl_time=max(p.stat().st_mtime for d in ('lab','rtl') for p in (root/d).glob('*') if p.is_file() and p.suffix in ('.v','.vh','.qsf','.qpf','.sdc','.hex'))
test_time=max(rtl_time,max(p.stat().st_mtime for p in (root/'tests').glob('*.v')))
require(sof.stat().st_mtime>=rtl_time,'SOF anterior a las fuentes')
for ext in ('flow.rpt','fit.summary','sta.summary','sta.rpt','asm.rpt','fit.rpt','map.rpt'):
    p=out/('lane.'+ext);require(p.is_file() and p.stat().st_mtime>=rtl_time,'reporte faltante o anterior: '+ext)
flow=read(out/'lane.flow.rpt');fit=read(out/'lane.fit.summary');sta=read(out/'lane.sta.summary');detail=read(out/'lane.sta.rpt')
require(re.search(r'Flow Status\s*;\s*Successful',flow),'Full compilation no exitosa')
require('Fitter Status : Successful' in fit and '10CL120ZF484I8G' in fit,'Fitter/dispositivo')
groups=re.findall(r'Type\s*:\s*(.*?)\nSlack\s*:\s*([-\d.]+)\nTNS\s*:\s*([-\d.]+)',sta)
require(len(groups)>=12 and all(float(s)>=0 and float(t)==0 for _,s,t in groups),'slack/TNS/modelos')
for kind in ('Setup','Hold'):
    sub=[float(s) for n,s,t in groups if kind in n];require(len(sub)>=3 and min(sub)>0,'margen '+kind)
for label in ('Illegal Clocks','Unconstrained Clocks','Unconstrained Input Ports','Unconstrained Output Ports','Unconstrained Input Port Paths','Unconstrained Output Port Paths'):
    require(re.search(r'; '+label+r'\s*;\s*0\s*;\s*0\s*;',detail),'revisar '+label)
fr=read(out/'lane.fit.rpt');mm=re.search(r';\s*M9Ks?\s*;\s*([\d,]+)\s*/\s*([\d,]+)',fr);le=re.search(r'Total logic elements\s*:\s*([\d,]+)\s*/\s*([\d,]+)',fit)
require(mm and int(mm[1].replace(',',''))<=432 and int(mm[2].replace(',',''))==432,'M9K')
require(le and int(le[1].replace(',',''))<=119088 and int(le[2].replace(',',''))==119088,'LE')
require(re.search(r'pixels_rtl_0[^\n]*Simple Dual Port[^\n]*614400\s*;\s*4\s*;\s*614400\s*;\s*4',read(out/'lane.map.rpt')),'revisar inferencia framebuffer')
logs={'base':'PASS two swaps','cadence':'PASS host scene','scene':'PASS driver packet','filter':'PASS 32768','ingress':'PASS live video','gia':'PASS GIA','tmu':'PASS TMU','vga':'PASS VGA','novagpu_unified':'PASS tb_novagpu_unified','scenes_host':'PASS repeated JPG','scenes_rom':'PASS ROM rotates'}
for n in ('video_rc_0','video_rc_midline','video_rc_blank','video_rc_sync'):logs[n]='PASS HDL autonomous 720p'
for name,token in logs.items():
    p=result/(name+'.log');require(p.is_file() and p.stat().st_mtime>=test_time,'log HDL nuevo faltante: '+name);require(token in read(p),'no PASS en '+name)
for pattern in ('rc_*_fb_*.ppm','rc_*_pins_*.ppm','host_fb_*.ppm','host_pins_*.ppm','rom_fb_*.ppm','rom_pins_*.ppm'):
    require(any(p.stat().st_mtime>=test_time for p in (result/'diagnostico_hdl').glob(pattern)),'captura HDL faltante '+pattern)
base=read(result/'base.log');cad=read(result/'cadence.log')
rom=[(int(c),h.lower()) for c,h in re.findall(r'render_cycles=\s*(\d+).*?hash=([0-9a-fA-F]+)',base)]
host=re.search(r'PASS host scene: triangles=\s*(\d+) TTU=\s*(\d+) texture=\s*(\d+) writes=\s*(\d+) colored=\s*(\d+) shadow fragments=\s*(\d+) cycles=\s*(\d+)',cad)
require(len(rom)==2 and host,'faltan metricas de referencia')
host=tuple(map(int,host.groups()));require(host[:4]==(14,12,256,307200),'regresion geometria/textura/escrituras')
require(max([host[-1]]+[x[0] for x in rom])<=1237500,'render excede presupuesto nominal')
if rom!=[(980702,'41e48dba'),(846317,'0ffbb8a4')] or host!=(14,12,256,307200,85144,4309,916069):
    note=result/'ACEPTACION_METRICAS.md';require(note.is_file() and note.stat().st_mtime>=test_time and len(read(note).strip())>=100,f'metricas cambiaron, documentar y revisar: ROM={rom}; HOST={host}')
lines=[fit,f'M9K {mm[1]}/{mm[2]}']+[f'{n}: {s} ns; TNS {t} ns' for n,s,t in groups]+[f'SHA256 lane.sof {digest}',f'ROM={rom}; HOST={host}','CALIFICACION DIGITAL: PASS. PRUEBA FISICA PENDIENTE.']
(result/'CIERRE_RC1.txt').write_text('\n'.join(lines)+'\n',encoding='utf-8');print(lines[-1]);print(digest)
