#ifndef NOVAGL_H
#define NOVAGL_H
#ifdef __cplusplus
extern "C" {
#endif
#define GL_TRIANGLES 4
#define GL_QUADS 7
#define GL_MODELVIEW 0x1700
#define GL_PROJECTION 0x1701
#define GL_NO_ERROR 0
#define GL_INVALID_ENUM 0x500
#define GL_INVALID_VALUE 0x501
#define GL_INVALID_OPERATION 0x502
#define GL_STACK_OVERFLOW 0x503
#define GL_STACK_UNDERFLOW 0x504
#define GL_OUT_OF_MEMORY 0x505
void novaInit(void);
void novaMaterial(unsigned caster,unsigned receiver);
void novaExposure(unsigned rgb);
int novaWriteScene(const char *path);
unsigned glGetError(void);
void glMatrixMode(unsigned mode);
void glLoadIdentity(void);
void glLoadMatrixf(const float *m);
void glMultMatrixf(const float *m);
void glPushMatrix(void);
void glPopMatrix(void);
void glTranslatef(float x,float y,float z);
void glScalef(float x,float y,float z);
void glRotatef(float degrees,float x,float y,float z);
void glOrtho(double l,double r,double b,double t,double n,double f);
void glFrustum(double l,double r,double b,double t,double n,double f);
void glColor3f(float r,float g,float b);
#define GL_TEXTURE_2D 0x0de1
#define GL_RGB 0x1907
#define GL_UNSIGNED_BYTE 0x1401
void glEnable(unsigned cap);
void glDisable(unsigned cap);
void glTexCoord2f(float s,float t);
void glTexImage2D(unsigned target,int level,int format,int width,int height,int border,
                  unsigned srcformat,unsigned type,const void *pixels);
void glBegin(unsigned mode);
void glVertex3f(float x,float y,float z);
void glEnd(void);
#ifdef __cplusplus
}
#endif
#endif
