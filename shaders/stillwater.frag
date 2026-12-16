#version 460 core
#include <flutter/runtime_effect.glsl>
precision highp float;
uniform float time;
uniform vec4 impact;
uniform vec4 previous;
out vec4 fragColor;

// Slope of a travelling, dispersive wave train. Work on the water plane,
// then project the normal back into the line of sight.
vec2 wake(vec2 point,vec4 hit) {
  float t=hit.z;
  if (t<=0.0 || t>4.0) return vec2(0.0);
  vec2 d=(point-hit.xy)*vec2(1.0,2.81);
  float r=max(length(d),0.01);
  float front=t*(137.0-13.0*t);
  float lag=front-r;
  float k=lag/(14.0+6.0*t);
  float wave=sin(5.1*k+0.29*k*k)*exp(-0.49*abs(k))*smoothstep(-0.6,0.2,k);
  float attenuation=hit.w*0.041*exp(-0.74*t)*smoothstep(0.0,0.056,t)
                   *(1.0-smoothstep(2.8,4.0,t))*smoothstep(0.0,6.0,r);
  float cavity=sin(31.0*t)*exp(-9.0*t-0.002*r*r);
  return d/r*(wave*attenuation+0.51*cavity);
}

void main(){
  vec2 point=FlutterFragCoord().xy;
  vec2 p=(point-vec2(252.0,293.0))/vec2(224.0,95.0);
  float alpha=1.0-smoothstep(0.37,1.0,length(p));
  if(alpha<0.001){fragColor=vec4(0.0);return;}
  vec2 w=wake(point,impact)+wake(point,previous);
  float h=p.y*1.9;
  float flow=sin(5.1*p.x+2.7*h+time*0.47)+0.4*sin(11.9*p.x-7.5*h-time*0.89);
  float fine=sin(22.0*p.x+48.7*h+flow*3.1+time);
  float slope=0.016*sin(h*26.7+flow*2.35+time*0.86)
       +0.010*sin(h*53.1-p.x*9.3+1.6*flow-time*0.93)+0.006*fine;
  vec3 normal=normalize(vec3(w.x+flow*0.013,w.y+slope,1.0));
  vec3 eye=normalize(vec3(-0.22*p.x,1.0,0.33+0.065*p.y));
  vec3 ray=reflect(-eye,normal);
  float fresnel=0.021+0.979*pow(1.0-clamp(dot(eye,normal),0.0,1.0),5.0);
  vec3 deep=mix(vec3(0.012,0.066,0.16),vec3(0.033,0.29,0.38),0.55+0.4*flow/1.5);
  vec3 sky=mix(vec3(0.055,0.14,0.28),vec3(0.29,0.58,0.85),smoothstep(0.06,0.47,ray.z));
  float band=ray.x+0.012*flow+0.026;
  float mirrorLight=exp(-92.0*band*band-28.0*(ray.z-0.31)*(ray.z-0.31));
  float glitter=exp(-760.0*band*band-980.0*(ray.z-0.348)*(ray.z-0.348));
  float crest=exp(-460.0*(ray.z-0.47)*(ray.z-0.47));
  vec3 light=mix(deep,sky,fresnel)+vec3(0.07,0.20,0.30)*mirrorLight
     +vec3(0.57,0.69,0.78)*glitter+vec3(0.42,0.63,0.72)*crest;
  light+=vec3(0.07,0.29,0.38)*smoothstep(0.04,0.36,length(w));
  fragColor=vec4(min(light,vec3(1.0))*alpha,alpha);
}
