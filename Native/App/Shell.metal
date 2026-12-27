#include <metal_stdlib>
using namespace metal;

// Render each visual state once. RealityKit samples these tiles while it
// handles stereo rendering and animates the shell as a single entity.
struct Raster {
    float4 clip [[position]];
    float2 xy;
    int4 flags [[flat]];
    int hand [[flat]];
    int won [[flat]];
    int sides [[flat]];
};

vertex Raster shellVertex(uint id [[vertex_id]], uint tile [[instance_id]],
                          constant uint2 &grid [[buffer(0)]]) {
    const float2 corners[] = {{0,0},{1,0},{0,1},{0,1},{1,0},{1,1}};
    float2 uv=corners[id];
    int col=int(tile % grid.x);
    int row=int(tile / grid.x);
    float2 clip=(float2(col,row)+uv)/float2(grid)*2.f-1.f;
    int highlight=row%6;
    int clue=col<21 ? col%7 : -1;
    int mark=clue<0 ? col-23 : 0;
    int status=clue<0 ? 0 : col/7-1;
    int hand=highlight==3 ? -1 : highlight==4 ? 1 : 0;
    return {float4(clip,0,1),(uv-.5f)/.44f,
            int4(clue,mark,highlight<3 ? highlight : 0,status),hand,highlight==5,row<6?6:5};
}

static float line(float v,float halfWidth){
    float w=max(fwidth(v)*.5f,.0001f);
    return 1.f-smoothstep(halfWidth-w,halfWidth+w,abs(v));
}
fragment half4 shellFragment(Raster in [[stage_in]], texture2d<float> atlas [[texture(0)]]) {
    constexpr sampler smoothSampler(filter::linear,mip_filter::linear,address::clamp_to_edge);
    int clue=in.flags.x, mark=in.flags.y, focus=in.flags.z, status=in.flags.w;
    float2 p=in.xy;
    float r=0;
    for(int i=0;i<in.sides;i++){
        float angle=(2*i+1)*M_PI_F/in.sides;
        r=max(r,dot(p,float2(cos(angle),sin(angle))));
    }
    r=min(1.f,r/cos(M_PI_F/in.sides));
    float g=length(p);
    float shade=.52f+.15f*p.y-.07f*p.x;
    float3 color=mix(float3(.06,.08,.18),float3(.22,.24,.47),shade);
    color+=float3(.035,.025,.062)*(1-r*r);
    float3 trim=float3(.51,.55,.96);
    if(clue>=0)color*=float3(.60,.65,.76);
    if(mark<0)color*=.61f;
    if(mark>0){
        trim=float3(.36,1,.92);
        color=mix(float3(.02,.42,.48),float3(.18,.82,.77),shade);
        color+=float3(.07,.18,.17)*exp(-4*g*g);
    }
    if(status<0){trim=float3(1,.36,.51);color+=float3(.26,.02,.04);}
    if(focus>0){trim=float3(1,.8,.38);color+=trim*(.06f*focus);}
    if(in.won!=0){trim=float3(.27,1,.76);color+=trim*.08f;}
    if(in.hand!=0){
        trim=in.hand<0?float3(.8,.64,1):float3(.55,1,.94);
        color+=trim*.16f;
    }
    float w=(in.hand!=0||focus>0||in.won!=0)?.055f:.022f;
    float rim=r*r*r;
    color+=trim*.08f*rim*rim;
    color=mix(color,trim,line(1-r,w)*(mark>0||w>.03f?.94f:.54f));
    if(clue>=0){
        float2 uv=clamp(float2(p.x,-p.y)/1.25f+.5f,.01f,.99f);
        uv.x=(float(clue)+uv.x)/8.f;
        float a=atlas.sample(smoothSampler,uv).r;
        float3 ink=status<0?float3(1,.54,.63):status>0?float3(.51,.72,.80):float3(.95,.96,1);
        color=mix(color,ink,a);
    }else if(mark>0){
        float cut=abs(p.x)*1.23f+abs(p.y);
        float3 gem=p.x<0?float3(.98,1,1):float3(.71,1,.98);
        if(p.y<0)gem-=float3(.22,.05,.04);
        color=mix(color,gem,1-smoothstep(.34f,.36f,cut));
        color+=float3(.3,.45,.45)*line(cut-.35f,.016f);
        if(mark>1)color+=.34f*line(cut-.49f,.014f);
    }else if(mark<0){
        color=mix(color,float3(.69,.68,.87),line(abs(p.x)-abs(p.y),.041f)*(1-smoothstep(.27f,.30f,g)));
        if(mark< -1)color+=.36f*line(g-.39f,.013f);
    }else{
        color=mix(color,float3(.60,.66,.94),line(abs(p.x)+abs(p.y)-.105f,.019f)*.85f);
    }
    // The tile texture is sRGB. The palette above is expressed in display values.
    return half4(half3(powr(saturate(color),float3(2.2))),1);
}
