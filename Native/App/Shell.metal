#include <metal_stdlib>
using namespace metal;

struct Vertex { float4 point, center; };
struct Eye { float4x4 projection, view; };
struct Frame {
    Eye eyes[2];
    float4x4 model;
    int4 info; // selected face, hand, complete, unused
};
struct Raster {
    float4 clip [[position]];
    float2 xy;
    float edge;
    float light;
    int4 flags [[flat]];
    int hand [[flat]];
    int won [[flat]];
};

vertex Raster shellVertex(uint id [[vertex_id]], ushort eyeID [[amplification_id]],
                          device const Vertex *vertices [[buffer(0)]],
                          device const char4 *flags [[buffer(1)]],
                          constant Frame &frame [[buffer(2)]]) {
    Vertex v=vertices[id];
    Eye eye=frame.eyes[eyeID];
    // Print the markings in shell space. Both eyes see the same pattern,
    // even when the viewer rolls their head or a face crosses a pole.
    float3 n=-normalize(v.center.xyz);
    float3 axis=abs(n.y)<.99f ? float3(0,1,0) : float3(0,0,1);
    float3 right=normalize(cross(axis,n));
    float3 up=cross(n,right);
    float3 d=(v.point.xyz-v.center.xyz)/v.center.w;
    float2 xy=float2(dot(d,right),dot(d,up));
    float4 world=frame.model*float4(v.point.xyz*3.f,1.f);
    float4 clip=eye.projection*(eye.view*world);
    int face=int(id/18);
    float3 worldNormal=(frame.model*float4(n,0.f)).xyz;
    float light=dot(worldNormal,normalize(float3(-.38f,.87f,.32f)));
    return {clip,xy,v.point.w,light,int4(flags[face]),face==frame.info.x ? frame.info.y : 0,frame.info.z};
}

static float line(float v,float halfWidth){
    float w=max(fwidth(v)*.5f,.0001f);
    return 1.f-smoothstep(halfWidth-w,halfWidth+w,abs(v));
}
fragment half4 shellFragment(Raster in [[stage_in]], texture2d<float> atlas [[texture(0)]]) {
    constexpr sampler smoothSampler(filter::linear,mip_filter::linear,address::clamp_to_edge);
    int clue=in.flags.x, mark=in.flags.y, focus=in.flags.z, status=in.flags.w;
    float r=in.edge;
    float2 p=in.xy;
    float g=length(p);
    float shade=.42f+.37f*in.light+.11f*p.y;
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
    // The compositor target is sRGB. The palette above is expressed in display values.
    return half4(half3(powr(saturate(color),float3(2.2))),1);
}
