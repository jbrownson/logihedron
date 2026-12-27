#include "../Core/Motion.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
static const LGVector front={0,0,-1},zero={0};
static float yaw(LGRotation q){return -2*atan2f(q.y,q.w);}
static float flick(int fps,float coast){
    LGMotion m={0};
    lg_begin(&m,front,zero,0,4,coast);
    lg_move(&m,(LGVector){.0091f,0,0},.01);
    assert(fabsf(yaw(lg_frame(&m,.01)))<.0001f);
    for(int i=2;i<=20;i++){
        lg_move(&m,(LGVector){.006f*i,0,0},i*.01);
        lg_frame(&m,i*.01);
    }
    assert(!lg_release(&m,.2,false));
    float prev=0;
    for(int i=1;i<=fps*2;i++){
        float a=yaw(lg_frame(&m,.2+(double)i/fps));
        assert(isfinite(a) && a>=prev-.00001f);
        prev=a;
    }
    return prev;
}
int main(void){
    LGMotion m={0};
    lg_begin(&m,front,zero,0,4,.25f);
    lg_move(&m,(LGVector){.005f,0,.12f},.04);
    assert(lg_release(&m,.4,false));
    assert(!lg_release(&m,.41,false));
    lg_begin(&m,front,zero,1,4,.25f);
    lg_move(&m,(LGVector){.05f,0,0},1.03);
    assert(!lg_release(&m,1.03,false));
    lg_frame(&m,1.04);
    lg_begin(&m,front,zero,1.05,4,.25f);
    assert(!lg_release(&m,1.06,false));
    lg_begin(&m,front,zero,2,4,.25f);
    assert(!lg_release(&m,2.1,true));
    float a=flick(90,.24f);
    for(int hz=60;hz<=120;hz+=5)assert(fabsf(flick(hz,.24f)-a)<.001f);
    assert(a>flick(90,0)+.3f);
    printf("12 cm drag: %.1f degrees without inertia, %.1f with inertia. Motion tests passed.\n",flick(90,0)*57.296f,a*57.296f);
}
