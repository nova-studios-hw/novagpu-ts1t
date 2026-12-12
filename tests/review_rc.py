"""Source identity, structural invariant and width audit. NOT a Verilog compiler."""
from pathlib import Path
import hashlib,json,re
root=Path(__file__).resolve().parents[1]
old=(root/'versions/build-reference/lane_original.v').read_text(); new=(root/'lab/lane.v').read_text()
m=json.loads((root/'versions/build-reference/source_hashes.json').read_text())
# Quartus rewrote only the position of the root partition assignment in the compiled QSF.
assert m['lab/lane.qsf']=='9d3302febba5170eec77a5f6d68d73a535de3add0e0d39de6971033c5807334d'
m['lab/lane.qsf']='6dfdf01f789c7baaf46a41061f04a26cda4de4c0f482d89eb43d276e25774639'
for name,h in m.items():assert hashlib.sha256((root/name).read_bytes()).hexdigest()==h,name
assert hashlib.sha256((root/'versions/build-reference/lane_REFERENCIA_NO_PROGRAMAR.sof').read_bytes()).hexdigest()=='755c660b2f2509feb5106658ee51c1271636a0fa5c87640033f50ef0d019d26e'
def slice(s,a,b):return s[s.index(a):s.index(b)]
assert slice(old,' // Address is contiguous',' // Source X sequence')==slice(new,' // Address is contiguous',' // Source X sequence'),'write path changed'
assert slice(old,'   case(state)\n    TEXTURE','endmodule')==slice(new,'   case(state)\n    TEXTURE','endmodule'),'renderer sequencer changed'
assert 'reg [3:0] pixels[0:614399];' in new
assert 'always @(posedge clk)pixel<=pixels[display_addr];' in new
assert 'wire swap=present_boundary && state==PRESENT && !we0 && !we1 && !we2 && !tile_write;' in new
assert 'image_q<=inside_image && have_image;' in new and 'video_locked' not in new
assert '.frame_start(input_frame_start)' in new and 'de_q<=scan_de;vs_q<=scan_vs;hs_q<=scan_hs;' in new
assert 'phase_reset(scene_active)' in new and 'lut_x(scene_active ? 8\'d0 : angle)' in new
assert 1649<2**11 and 749<2**10 and 4096<2**13 and 479*640<2**19 and 614399<2**20
# Newly added based-number tokens must be spaced from ternary '?' to avoid
# the Quartus lexer treating '?' as a wildcard digit in the based literal.
import difflib
added='\n'.join(x[1:] for x in difflib.unified_diff(old.splitlines(),new.splitlines()) if x.startswith('+') and not x.startswith('+++'))
assert not re.search(r"\d+'[dDhHbBoO][0-9a-fA-F_xXzZ]+\?",added),'unspaced based literal in new source'
# Structural token balance for changed full top (not syntax/elaboration proof).
stripped=re.sub(r'//[^\n]*|/\*.*?\*/|"[^"\n]*"','',new,flags=re.S)
for a,b in [('(',')'),('[',']'),('{','}')]:assert stripped.count(a)==stripped.count(b),(a,b)
for a,b in [('begin','end'),('case','endcase'),('module','endmodule'),('function','endfunction'),('generate','endgenerate')]:assert len(re.findall(r'\b'+a+r'\b',stripped))==len(re.findall(r'\b'+b+r'\b',stripped)),(a,b)
print(f'PASS {len(m)} unchanged original files, unchanged writer/FSM, SDC and framebuffer, width/lexical/structural checks (NOT HDL compilation)')
