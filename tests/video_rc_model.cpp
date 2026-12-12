// Executable C++ cycle model of the lane changes, NOT a Verilog simulation.
// Independent oracle: direct division, literal 720p pin intervals, CRC bytes.
#include <array>
#include <algorithm>
#include <cstdint>
#include <fstream>
#include <iostream>
#include <stdexcept>
#include <string>
#include <vector>
using namespace std;
constexpr int W=640,H=480,N=W*H,HT=1650,VT=750,F=HT*VT,P=1280*720;
using Byte=uint8_t;
using Pic=vector<Byte>;
using Packet=array<Byte,1536>;
void check(bool ok,const string& msg){if(!ok)throw runtime_error(msg);}
Pic readbin(const string& name){ifstream f(name,ios::binary);check(bool(f),name);return Pic(istreambuf_iterator<char>(f),{});}
Packet loadpacket(const string& name){auto p=readbin(name);check(p.size()==1536,"packet size");Packet r{};copy(p.begin(),p.end(),r.begin());return r;}
uint32_t crc32msb(const Packet& p){uint32_t crc=0xffffffff;for(int i=0;i<23*64+8;i++)for(int b=7;b>=0;b--){bool top=((crc>>31)^(p[i]>>b))&1;crc=(crc<<1)^(top?0x04c11db7u:0u);}return crc;}
uint32_t word(const Packet& p,int i){return (uint32_t(p[i])<<24)|(uint32_t(p[i+1])<<16)|(uint32_t(p[i+2])<<8)|p[i+3];}
uint32_t palette(int c){if(c==1)return 0x2e555f;return (85*(c>>2)<<16)|((c&2)?0xff00:0)|((c&1)?255:0);}
void ppm(const string& n,const vector<uint32_t>& p,int w,int h){ofstream f(n,ios::binary);check(bool(f),n);f<<"P6\n"<<w<<' '<<h<<"\n255\n";for(auto c:p){f.put(char(c>>16));f.put(char(c>>8));f.put(char(c));}}
struct Pin{bool de=false,hs=false,vs=false;uint32_t rgb=0;};
struct Input { bool de=false,hs=false,vs=false,bit=false; };
struct Ingress {
 int x=0,y=0,blank=0,row=0,accepted=0,rejected=0,commits=0,bitidx=0;
 bool prevde=false,prevvs=false,synced=false,pending=false,active=false;
 uint32_t crc=0xffffffff;
 Packet staging{},front{};
 void step(Input in,bool boundary){
  bool start=!in.de&&(blank==4095||((in.vs&&!prevvs)&&(y==0||y>=720)));
  // Use old pending to model nonblocking assignments when boundary coincides.
  bool oldpending=pending;
  if(boundary&&oldpending){front=staging;pending=false;active=true;commits++;}
  if(start){synced=!oldpending;row=0;crc=0xffffffff;bitidx=0;}
  else if(in.de&&y<96&&(y%4)==2&&x<1024&&(x%2)&&synced&&!oldpending){
   int r=y/4;
   if(r!=row){synced=false;}
   else {
    int n=r*512+x/2;staging[n/8]=(staging[n/8]&~(1<<(7-n%8)))|(int(in.bit)<<(7-n%8));
    if(r!=23||x<128)crc=(crc<<1)^((((crc>>31)^in.bit)&1)?0x04c11db7u:0u);
    bitidx++;
    if(x==1023){row++;if(r==23){synced=false;uint32_t ctl=word(staging,23*64+4);bool ok=word(staging,23*64)==0x4e475031&&!(ctl>>8)&&(ctl&15)>0&&(ctl&15)<=14&&((ctl>>4)&15)<=12&&((ctl>>4)&15)<=(ctl&15)&&word(staging,23*64+8)==crc;
     if(ok){check(bitidx==12288,"bad sample count");check(crc==crc32msb(staging),"CRC oracle disagreement");pending=true;accepted++;}else rejected++;}}
   }
  }
  if(in.de){blank=0;x=min(1280,x+1);}else{x=0;blank=min(4096,blank+1);}
  if(start)y=0;else if(prevde&&!in.de&&y<720)y++;
  prevde=in.de;prevvs=in.vs;
 }
};
struct Scan {
 int x=0,y=720,col=0,hp=0,vp=0,row=0,front=0,swaps=0;
 bool have=false;
 Pic ram=Pic(2*N,0),seen=Pic(N,0);
 struct Write {bool valid=false;int pos=0,bank=0;Byte code=0;};
 Write w0,w1,w2;
 int writes=0;
 Pin q,d,out;
 Pin step(bool issue,int pos,Byte code,bool present){
  bool de=x<1280&&y<720,inside=de&&x>=160&&x<1120;
  bool hsync=x>=1390&&x<1430,vsync=y>=725&&y<730;
  int adr=front*N+row+col;
  check(adr>=front*N&&adr<(front+1)*N,"read outside front");
  if(inside)check(row+col==(2*y/3)*640+2*(x-160)/3,"source address oracle");
  Pin next{de,hsync,vsync,inside&&have?palette(ram[adr]):0};
  if(w2.valid){check(w2.bank!=front&&w2.pos>=0&&w2.pos<N,"write front/range");check(!seen[w2.pos],"duplicate write");ram[w2.bank*N+w2.pos]=w2.code;seen[w2.pos]=1;writes++;}
  if(x==0&&y==720&&present&&!w0.valid&&!w1.valid&&!w2.valid&&!issue){check(writes==N,"partial swap");front^=1;have=true;swaps++;writes=0;fill(seen.begin(),seen.end(),0);}
  w2=w1;w1=w0;w0={issue,pos,1-front,code};
  if(x==1649){x=0;if(y==749){y=0;row=vp=0;}else{if(y<719){if(vp!=0)row+=640;vp=(vp+1)%3;}y++;}}
  else x++;
  if(!inside){col=hp=0;}else{if(hp!=0&&col<639)col++;hp=(hp+1)%3;}
  out=d;d=q;q=next;return out;
 }
};
struct Capture {
 int x=0,y=-1,lines=0,hswidth=0,vswidth=0,dewidth=0,n=0,frames=0,last_v_tick=-1,last_h_tick=-1;
 bool prevhs=false,prevvs=false,prevde=false,locked=false;
 vector<uint32_t> pic=vector<uint32_t>(P,0);
 void step(Pin p,int t,const Scan& s,const Pic& a,const Pic& b,const string& prefix,bool dump){
  if(p.hs)hswidth++;
  if(p.vs)vswidth++;
  if(p.de)dewidth++;
  if(!p.hs&&prevhs){check(hswidth==40,"HS width");hswidth=0;}
  if(!p.vs&&prevvs){check(vswidth==8250,"VS width");vswidth=0;}
  if(!p.de&&prevde){check(dewidth==1280,"DE width");dewidth=0;}
  if(p.vs&&!prevvs){if(locked){check(n==P,"incomplete frame");check(t-last_v_tick==F,"VS period");}locked=true;last_v_tick=t;lines=0;n=0;}
  if(p.hs&&!prevhs){if(last_h_tick>=0)check(t-last_h_tick==HT,"HS period");last_h_tick=t;if(locked)lines++;}
  if(p.de&&locked){if(!prevde)x=0;y=lines-25;check(y>=0&&y<720&&x>=0&&x<1280,"pin coordinate");
   uint32_t expect=0;
   if(s.have&&x>=160&&x<1120){const auto& bank=s.swaps==2?b:a;expect=palette(bank[(2*y/3)*640+2*(x-160)/3]);}
   if(p.rgb!=expect)throw runtime_error("first pin mismatch ("+to_string(x)+","+to_string(y)+")");
   pic[y*1280+x]=p.rgb;x++;n++;
   if(x==1280&&y==719){check(n==P,"frame size");frames++;if(dump&&s.have&&frames<=4)ppm(prefix+"_pins_"+to_string(frames)+".ppm",pic,1280,720);}
  }
  prevhs=p.hs;prevvs=p.vs;prevde=p.de;
 }
};
int main(){try{
 auto a=readbin("tests/pattern_0.bin"),b=readbin("tests/pattern_1.bin");check(a.size()==N&&b.size()==N,"patterns");
 auto pa=loadpacket("resultados/scene.bin"),pb=loadpacket("resultados/scene_b.bin"),bad=pa;bad[203]^=32;
 check(crc32msb(pa)==word(pa,23*64+8)&&crc32msb(pb)==word(pb,23*64+8)&&crc32msb(bad)!=word(bad,23*64+8),"packet CRC preconditions");
 string dir="resultados/diagnostico_modelo/";
 for(int trial=0;trial<4;trial++){
  Scan s;Capture c;Ingress rx;int job=0,pos=0,oldswap=0;
  // Different source phase at output reset, inverted polarity, no sync,
  // dropped DE line, then complete interruption and recovery. Output clock stays running.
  int offset[4]={0,203251,1196327,1204513};
  for(int t=0;t<13*F;t++){
   int ti=t+offset[trial],ff=ti/F,h=ti%HT,v=(ti%F)/HT;
   bool inv=trial==1,drop=ff==5&&v==200,absent=ff==6;
   Input in{!absent&&!drop&&v<720&&h<1280,bool((!absent&&(h>=1390&&h<1430))^inv),bool((!absent&&(v>=725&&v<730))^inv),false};
   if(trial==2){in.hs=false;in.vs=false;} // acquire only via long DE gap
   if(trial==3&&ff==5&&v==100&&h==1500)in.vs=true;
   const Packet& pkg=ff<5?pa:ff<8?bad:pb;
   if(in.de&&v<96&&h<1024){int bit=(v/4)*512+h/2;in.bit=(pkg[bit/8]>>(7-bit%8))&1;}
   bool boundary=s.x==0&&s.y==720;
   rx.step(in,boundary);
   if(s.swaps!=oldswap){oldswap=s.swaps;job++;pos=0;}
   bool issue=job<3&&pos<N;bool present=job<3&&pos==N&&s.writes==N;
   Byte code=issue?(job==1?b[pos]:a[pos]):0;
   int before=s.swaps;Pin p=s.step(issue,pos,code,present);
   if(issue)pos++;
   if(s.swaps!=before){const auto& ex=s.swaps==2?b:a;vector<uint32_t> fb(N);for(int i=0;i<N;i++){check(s.ram[s.front*N+i]==ex[i],"FB mismatch");fb[i]=palette(ex[i]);}if(trial==0)ppm(dir+"rc_fb_"+to_string(s.swaps)+".ppm",fb,W,H);}
   c.step(p,t,s,a,b,dir+"rc",trial==0);
   if(rx.active){check(rx.front==pa||rx.front==pb,"corrupted/mixed active scene");if(ff>=5&&ff<8)check(rx.front==pa,"bad packet changed active A");}
  }
  check(s.swaps==3&&c.frames>=12,"video coverage");check(rx.accepted>=3&&rx.rejected>=1&&rx.commits>=3&&rx.front==pb,"ingress coverage trial="+to_string(trial)+" accepts="+to_string(rx.accepted)+" rejects="+to_string(rx.rejected)+" commits="+to_string(rx.commits)+" B="+to_string(rx.front==pb));
  cout<<"PASS model reset phase="<<offset[trial]<<" complete_pin_frames="<<c.frames<<" pixels="<<int64_t(c.frames)*P<<" swaps="<<s.swaps<<" first_bad=none accepts="<<rx.accepted<<" rejects="<<rx.rejected<<" commits="<<rx.commits<<"\n";
 }
 cout<<"PASS autonomous scan, 720p timing, two banks, input interruption, CRC and reacquisition (C++ model ONLY)\n";
 }catch(const exception& e){cerr<<"FAIL "<<e.what()<<"\n";return 1;}}
