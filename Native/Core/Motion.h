#ifndef LOGIHEDRON_MOTION_H
#define LOGIHEDRON_MOTION_H
#include <stdbool.h>

typedef struct { float x,y,z; } LGVector;
typedef struct { float x,y,z,w; } LGRotation;

// Coordinates are right-handed and in metres. Times are monotonic seconds.
// Output rotation is relative to the orientation at pinch-down.
typedef struct {
    LGVector start, normal, target, filtered, velocity;
    double lastSample, lastFrame;
    float sensitivity, coast;
    bool down, dragged, caught;
} LGMotion;

void lg_begin(LGMotion *m, LGVector direction, LGVector grip, double now, float gain, float coast);
void lg_move(LGMotion *m, LGVector grip, double now);
bool lg_release(LGMotion *m, double now, bool cancelled);
LGRotation lg_frame(LGMotion *m, double now);
#endif
