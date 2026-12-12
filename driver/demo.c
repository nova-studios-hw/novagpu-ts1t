#include "novagl.h"
#include <stdio.h>
/* A flat shaded cube and two receiver triangles. Same camera as pose 0. */
int main(int argc,char **argv){
 const float p[16]={0.24f,0,0,0,0,0.32f,0.0144f,0,0,0.0384f,-0.12f,0,0,0.06f,0,1};
 const int corners[8][3]={{-1,-1,-1},{1,-1,-1},{-1,1,-1},{1,1,-1},
                         {-1,-1,1},{1,-1,1},{-1,1,1},{1,1,1}};
 const int quads[6][4]={{1,3,7,5},{0,4,6,2},{2,6,7,3},{0,1,5,4},{4,5,7,6},{0,2,3,1}};
 const float colors[6][3]={{1,.6f,.1f},{.2f,.8f,1},{1,.9f,.6f},{.5f,.8f,.5f},{1,.9f,1},{.6f,.5f,.6f}};
 unsigned char tex[256*3];int i,j;if(argc!=2){fprintf(stderr,"usage: demo scene.bin\n");return 2;}
 novaInit();
 for(i=0;i<256;i++){unsigned char c=(((i/4)^(i/64))&1)?220:255;tex[i*3]=tex[i*3+1]=tex[i*3+2]=c;}
 glEnable(GL_TEXTURE_2D);
 glTexImage2D(GL_TEXTURE_2D,0,GL_RGB,16,16,0,GL_RGB,GL_UNSIGNED_BYTE,tex);
 glMatrixMode(GL_PROJECTION);glLoadMatrixf(p);glMatrixMode(GL_MODELVIEW);
 novaMaterial(1,0);novaExposure(4);glPushMatrix();glRotatef(24,0,1,0);
 glBegin(GL_QUADS);for(i=0;i<6;i++){glColor3f(colors[i][0],colors[i][1],colors[i][2]);
 for(j=0;j<4;j++){const int *v=corners[quads[i][j]];glTexCoord2f((j>=2)?.99f:0,(j==1||j==2)?.99f:0);glVertex3f((float)v[0],(float)v[1],(float)v[2]);}}glEnd();
 glPopMatrix();novaMaterial(0,1);glBegin(GL_QUADS);glColor3f(.75f,.75f,.75f);
 glVertex3f(-5,-1.2f,-5);glVertex3f(-5,-1.2f,5);glVertex3f(5,-1.2f,5);glVertex3f(5,-1.2f,-5);glEnd();
 if(glGetError()||!novaWriteScene(argv[1]))return 1;return 0;
}
