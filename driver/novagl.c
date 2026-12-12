/* NovaGPU user-mode command driver. Matrices are column-major on the C API. */
#define _CRT_SECURE_NO_WARNINGS
#include "novagl.h"
#include <math.h>
#include <stdio.h>
#include <stdint.h>
#include <string.h>
typedef struct { float xyz[3]; unsigned rgb; uint8_t uv[2]; } Vertex;
typedef struct { Vertex v[3]; unsigned caster,receiver; } Face;
static float stack[2][32][16],projection[16];
static unsigned top[2],mode,error,primitive,count,used,caster,receiver,exposure,color;
static Face faces[14];
static unsigned texture_enabled, batch_texture;
static uint16_t texture[256];
static uint8_t uv[2];
static Vertex assembly[4];
static void fail(unsigned e){ if(!error) error=e; }
static int outside(void){ if(primitive){fail(GL_INVALID_OPERATION);return 0;}return 1; }
static float *matrix(void){return stack[mode][top[mode]];}
static void identity(float *m){ memset(m,0,64);m[0]=m[5]=m[10]=m[15]=1; }
void novaInit(void){
 memset(top,0,sizeof top); mode=error=primitive=count=used=caster=receiver=exposure=0;
 memset(texture,255,sizeof texture);uv[0]=uv[1]=0;
 texture_enabled=batch_texture=0;color=65535;identity(stack[0][0]);identity(stack[1][0]);
}
unsigned glGetError(void){unsigned e=error;error=0;return e;}
void novaMaterial(unsigned c,unsigned r){if(outside()){caster=!!c;receiver=!!r;}}
void novaExposure(unsigned rgb){if(outside()){if(rgb>7)fail(GL_INVALID_VALUE);else exposure=rgb;}}
void glMatrixMode(unsigned m){
 if(!outside())return;
 if(m!=GL_MODELVIEW && m!=GL_PROJECTION){fail(GL_INVALID_ENUM);return;}mode=m==GL_PROJECTION;
}
void glLoadIdentity(void){if(outside())identity(matrix());}
void glLoadMatrixf(const float *m){if(outside())memcpy(matrix(),m,64);}
void glMultMatrixf(const float *m){
 float v[16]={0},*a=matrix();int i,j,k;if(!outside())return;
 for(j=0;j<4;j++)for(i=0;i<4;i++)for(k=0;k<4;k++)v[4*j+i]+=a[4*k+i]*m[4*j+k];
 memcpy(a,v,64);
}
void glPushMatrix(void){
 if(!outside())return;if(top[mode]==31){fail(GL_STACK_OVERFLOW);return;}
 memcpy(stack[mode][top[mode]+1],matrix(),64);top[mode]++;
}
void glPopMatrix(void){
 if(!outside())return;if(!top[mode]){fail(GL_STACK_UNDERFLOW);return;}top[mode]--;
}
void glTranslatef(float x,float y,float z){float m[16];identity(m);m[12]=x;m[13]=y;m[14]=z;glMultMatrixf(m);}
void glScalef(float x,float y,float z){float m[16];identity(m);m[0]=x;m[5]=y;m[10]=z;glMultMatrixf(m);}
void glRotatef(float degrees,float x,float y,float z){
 float m[16],len=sqrtf(x*x+y*y+z*z),a=degrees*0.01745329252f,c=cosf(a),s=sinf(a),t=1-c;
 if(!outside()||len==0)return;x/=len;y/=len;z/=len;identity(m);
 m[0]=x*x*t+c;m[4]=x*y*t-z*s;m[8]=x*z*t+y*s;
 m[1]=y*x*t+z*s;m[5]=y*y*t+c;m[9]=y*z*t-x*s;
 m[2]=z*x*t-y*s;m[6]=z*y*t+x*s;m[10]=z*z*t+c;glMultMatrixf(m);
}
void glOrtho(double l,double r,double b,double t,double n,double f){
 float m[16];if(!outside())return;if(r==l||t==b||f==n){fail(GL_INVALID_VALUE);return;}
 identity(m);m[0]=(float)(2/(r-l));m[5]=(float)(2/(t-b));m[10]=(float)(-2/(f-n));
 m[12]=(float)(-(r+l)/(r-l));m[13]=(float)(-(t+b)/(t-b));m[14]=(float)(-(f+n)/(f-n));glMultMatrixf(m);
}
void glFrustum(double l,double r,double b,double t,double n,double f){
 float m[16]={0};if(!outside())return;if(r==l||t==b||f==n||n<=0||f<=0){fail(GL_INVALID_VALUE);return;}
 m[0]=(float)(2*n/(r-l));m[5]=(float)(2*n/(t-b));m[8]=(float)((r+l)/(r-l));m[9]=(float)((t+b)/(t-b));
 m[10]=(float)(-(f+n)/(f-n));m[11]=-1;m[14]=(float)(-2*f*n/(f-n));glMultMatrixf(m);
}
static unsigned channel(float x,int n){return (unsigned)(fminf(1,fmaxf(0,x))*n+0.5f);}
void glColor3f(float r,float g,float b){color=channel(r,31)*2048+channel(g,63)*32+channel(b,31);}
void glTexCoord2f(float s,float t){
 if(!isfinite(s)||!isfinite(t)){fail(GL_INVALID_VALUE);return;}
 uv[0]=(uint8_t)((s-floorf(s))*256);uv[1]=(uint8_t)((t-floorf(t))*256);
}
void glEnable(unsigned cap){
 if(!outside())return;if(cap!=GL_TEXTURE_2D){fail(GL_INVALID_ENUM);return;}texture_enabled=1;
}
void glDisable(unsigned cap){
 if(!outside())return;if(cap!=GL_TEXTURE_2D){fail(GL_INVALID_ENUM);return;}texture_enabled=0;
}
void glTexImage2D(unsigned target,int level,int format,int width,int height,int border,
                  unsigned srcformat,unsigned type,const void *pixels){
 const uint8_t *p=(const uint8_t*)pixels;int i;
 if(!outside())return;
 if(target!=GL_TEXTURE_2D||srcformat!=GL_RGB||type!=GL_UNSIGNED_BYTE){fail(GL_INVALID_ENUM);return;}
 if(level||format!=GL_RGB||width!=16||height!=16||border||!pixels){fail(GL_INVALID_VALUE);return;}
 if(used){fail(GL_INVALID_OPERATION);return;}
 for(i=0;i<256;i++)texture[i]=(uint16_t)(((p[i*3]>>3)<<11)|((p[i*3+1]>>2)<<5)|(p[i*3+2]>>3));
}
void glBegin(unsigned p){
 if(!outside())return;if(p!=GL_TRIANGLES&&p!=GL_QUADS){fail(GL_INVALID_ENUM);return;}
 if(used && batch_texture!=texture_enabled){fail(GL_INVALID_OPERATION);return;}
 batch_texture=texture_enabled;
 if(used && memcmp(projection,stack[1][top[1]],64)){fail(GL_INVALID_OPERATION);return;}
 memcpy(projection,stack[1][top[1]],64);primitive=p;count=0;
}
static void emit(int a,int b,int c,unsigned rgb){
 Face *f=&faces[used++];f->v[0]=assembly[a];f->v[1]=assembly[b];f->v[2]=assembly[c];
 f->v[2].rgb=rgb;f->caster=caster;f->receiver=receiver;
}
void glVertex3f(float x,float y,float z){
 Vertex *v;float *m=stack[0][top[0]];int i;
 if(!primitive){fail(GL_INVALID_OPERATION);return;}
 if(m[3]!=0 || m[7]!=0 || m[11]!=0 || m[15]!=1){fail(GL_INVALID_OPERATION);return;}
 v=&assembly[count++];v->rgb=color;memcpy(v->uv,uv,2);
 for(i=0;i<3;i++)v->xyz[i]=m[i]*x+m[4+i]*y+m[8+i]*z+m[12+i];
 if(count==(primitive==GL_QUADS?4u:3u)){
  if(used+(primitive==GL_QUADS?2u:1u)>14){fail(GL_OUT_OF_MEMORY);count=0;return;}
  emit(0,1,2,color);if(primitive==GL_QUADS)emit(0,2,3,color);count=0;
 }
}
void glEnd(void){if(!primitive){fail(GL_INVALID_OPERATION);return;}primitive=0;count=0;}
/* Store field bytes starting at the least-significant end of a 512-bit row. */
static void put(uint8_t *row,int byte,uint32_t value,int bytes){
 int i;for(i=0;i<bytes;i++)row[63-byte-i]=(uint8_t)(value>>(8*i));
}
static uint32_t bits(float v){uint32_t u;memcpy(&u,&v,4);return u;}
int novaWriteScene(const char *path){
 uint8_t rows[24][64]={{0}};uint32_t crc=0xffffffff;unsigned i,j,k,n=1,casts=0;int pass;FILE *out;
 if(!outside()||!used||error)return 0;
 for(i=0;i<4;i++)for(j=0;j<4;j++){
  float v=projection[4*j+i];if(!isfinite(v))return 0;put(rows[0],4*(4*i+j),bits(v),4);
 }
 for(pass=1;pass>=0;pass--)for(i=0;i<used;i++){
  Face *f=&faces[i];uint8_t *row;if((int)f->caster!=pass)continue;row=rows[n++];casts+=f->caster;
  for(j=0;j<3;j++)for(k=0;k<3;k++){
   float v=f->v[j].xyz[k];int q=0;if(!isfinite(v)||fabsf(v)>2047)return 0;
   if(f->caster){if(fabsf(v)>63)return 0;q=(int)roundf(v*64);
    if(k==1&&(q<=-77||q>307))return 0;}
   put(row,4*(3*j+k),bits(v),4);put(row,38+2*(3*j+k),(uint32_t)q,2);
  }
  for(j=0;j<3;j++){put(row,58+2*j,f->v[j].uv[0],1);put(row,59+2*j,f->v[j].uv[1],1);}
  put(row,36,f->v[2].rgb,2);put(row,56,f->receiver|(exposure<<1),1);
 }
 if(casts>12)return 0;
 for(i=0;i<256;i++)put(rows[15+i/32],2*(i%32),batch_texture?texture[i]:65535,2);
 put(rows[23],60,0x4e475031,4);put(rows[23],56,casts*16+used,4);
 for(i=0;i<23*64+8;i++){
  uint8_t byte=rows[i/64][i%64];for(j=0;j<8;j++){
   unsigned topbit=(crc>>31)^((byte>>(7-j))&1);crc<<=1;if(topbit)crc^=0x04c11db7;
  }
 }
 put(rows[23],52,crc,4);out=fopen(path,"wb");if(!out)return 0;
 {size_t written=fwrite(rows,1,sizeof rows,out);int close_ok=fclose(out)==0;return written==sizeof rows&&close_ok;}
}
