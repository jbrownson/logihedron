#include "Motion.h"
#include <math.h>

static LGVector scale(LGVector a,float k){return (LGVector){a.x*k,a.y*k,a.z*k};}
static LGVector add(LGVector a,LGVector b){return (LGVector){a.x+b.x,a.y+b.y,a.z+b.z};}
static LGVector sub(LGVector a,LGVector b){return add(a,scale(b,-1));}
static float length(LGVector a){return sqrtf(a.x*a.x+a.y*a.y+a.z*a.z);}
static LGVector cross(LGVector a,LGVector b){
    return (LGVector){a.y*b.z-a.z*b.y,a.z*b.x-a.x*b.z,a.x*b.y-a.y*b.x};
}

void lg_begin(LGMotion *m,LGVector direction,LGVector grip,double now,float gain,float coast){
    bool moving = length(m->velocity)>.15f || length(sub(m->target,m->filtered))>.012f;
    *m=(LGMotion){.normal=scale(direction,1/fmaxf(1e-6f,length(direction))),.start=grip,
        .down=true,.caught=moving,.sensitivity=gain,.coast=coast,.lastSample=now,.lastFrame=now};
}

void lg_move(LGMotion *m, LGVector grip, double now){
    if(!m->down || now<m->lastSample)return;
    // Project the hand displacement onto the original tangent plane.
    // Looking elsewhere, or moving straight toward the tile, adds no rotation.
    LGVector turn=cross(m->normal,sub(grip,m->start));
    float travel=length(turn);
    const float slop=.009f;
    if(travel<=slop && !m->dragged)return;
    m->dragged=true;
    // A soft take-up removes the jump when the gesture crosses the tap radius.
    float d=fmaxf(0,travel-slop);
    LGVector next=scale(turn,m->sensitivity*d*d/((d+.004f)*fmaxf(1e-6f,travel)));
    float dt=(float)(now-m->lastSample);
    if(dt<.001f)return;
    LGVector v=scale(sub(next,m->target),1/dt);
    if(dt>.1f)m->velocity=(LGVector){0};
    else {
        // Reject isolated tracking spikes when estimating the release velocity.
        float speed=length(v);
        if(speed>5)v=scale(v,5/speed);
        m->velocity=add(m->velocity,scale(sub(v,m->velocity),-expm1f(-dt/.043f)));
    }
    m->lastSample=now;
    m->target=next;
}

bool lg_release(LGMotion *m,double now,bool cancelled){
    if(!m->down)return false;
    m->down=false;
    float speed=length(m->velocity);
    float gap=(float)fmax(0,now-m->lastSample);
    if(cancelled || !m->dragged || m->coast<=0 || gap>.085f || speed<.19f)
        m->velocity=(LGVector){0};
    else
        m->velocity=scale(m->velocity,fminf(speed-.14f,1.95f)*expf(-gap/.052f)/speed);
    return !cancelled && !m->dragged && !m->caught;
}

LGRotation lg_frame(LGMotion *m,double now){
    float dt=(float)fmax(0,now-m->lastFrame);
    m->lastFrame=fmax(now,m->lastFrame);
    if(dt>.15f){m->velocity=(LGVector){0};m->filtered=m->target;}
    if(!m->down && m->coast>0){
        float decay=expf(-dt/m->coast);
        m->target=add(m->target,scale(m->velocity,m->coast*(1-decay)));
        m->velocity=scale(m->velocity,decay);
        if(length(m->velocity)<.015f)m->velocity=(LGVector){0};
    }
    // Interpolate on the display clock, not at the irregular input cadence.
    // Settle gently at low speeds and shorten the time constant on a flick.
    float tau=.009f+.016f/(1+3*length(m->velocity));
    m->filtered=add(m->filtered,scale(sub(m->target,m->filtered),-expm1f(-dt/tau)));
    float a=length(m->filtered);
    LGVector xyz=scale(m->filtered,a<1e-6f?.5f:sinf(.5f*a)/a);
    return (LGRotation){xyz.x,xyz.y,xyz.z,cosf(.5f*a)};
}
