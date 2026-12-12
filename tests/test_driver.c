#include "../driver/novagl.h"
#include <assert.h>
#include <stdio.h>
int main(void){
 int i;
 novaInit();glEnd();assert(glGetError()==GL_INVALID_OPERATION);
 glPopMatrix();assert(glGetError()==GL_STACK_UNDERFLOW);
 for(i=0;i<31;i++)glPushMatrix();glPushMatrix();assert(glGetError()==GL_STACK_OVERFLOW);
 for(i=0;i<31;i++)glPopMatrix();assert(glGetError()==0);
 glMatrixMode(99);assert(glGetError()==GL_INVALID_ENUM);
 glBegin(GL_TRIANGLES);glLoadIdentity();assert(glGetError()==GL_INVALID_OPERATION);
 glVertex3f(0,0,0);glEnd();assert(!novaWriteScene("unused.bin"));
 glBegin(GL_TRIANGLES);for(i=0;i<45;i++)glVertex3f(0,0,0);glEnd();
 assert(glGetError()==GL_OUT_OF_MEMORY);
 novaInit();glBegin(GL_TRIANGLES);glVertex3f(0,0,0);glVertex3f(1,0,0);glVertex3f(0,1,0);glEnd();
 glMatrixMode(GL_PROJECTION);glTranslatef(1,0,0);glBegin(GL_TRIANGLES);assert(glGetError()==GL_INVALID_OPERATION);
 novaInit();novaMaterial(1,0);glBegin(GL_TRIANGLES);for(i=0;i<3;i++)glVertex3f(0,-2,0);glEnd();
 assert(!novaWriteScene("unused.bin"));puts("PASS driver matrix stack, invalid operations, limits, primitive assembly and TTU range");return 0;
}
