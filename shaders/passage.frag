#version 460 core
#include <flutter/runtime_effect.glsl>
precision highp float;

// All distances except texture UVs are in logical scene coordinates.
// z is time along the shot. w selects koi, impact or the deep-sea surface.
uniform vec4 scene;
uniform vec4 centerScale;
uniform vec2 nose;
uniform vec2 shoulder;
uniform vec2 tail;
uniform vec2 kickA;
uniform vec2 kickB;
uniform vec2 kickC;
uniform vec4 toolbar;
uniform vec4 oldCard;
uniform vec4 selectedCard;
uniform vec4 captionRows;
uniform vec4 animalBox;
uniform vec2 midBody;
uniform vec2 peduncle;
uniform vec2 kickD;
uniform vec2 kickE;
uniform vec4 stroke; // tail speed and depth, droplet scale, reserved
uniform vec4 impulse;
uniform float lastKick;
uniform sampler2D departing;
uniform sampler2D arriving;
uniform sampler2D swimmer;
out vec4 fragColor;

float square(float a) { return a*a; }
float envelope(float a) { return 1.0/(1.0+a*a); }

// An asymmetric capillary packet. The steep face of each crest is followed
// by a broader trough and a shorter, dispersive echo.
float crest(float x) {
  float primary = x*envelope(x*1.35)*envelope(x*.67);
  float q = x+2.35;
  float echo = q*envelope(q*1.6)*envelope(q*.81);
  float r = x+4.27;
  return 3.35*primary + 1.85*echo + .95*r*envelope(r*2.08)*envelope(r);
}

// A stroke leaves a swirling, outward travelling disturbance on its own
// side. Each wake coasts independently of the current location of the koi.
vec2 pulse(vec2 p, vec2 at, float age, float speed, float grit, float L) {
  if(age<=0.||age>.53) return vec2(0.);
  vec2 d=(p-at)/L-vec2(speed*.38,.10)*age;
  d.y*=1.13;
  float r=max(length(d),.001);
  float q=(r-.039-age*(1.71-.82*age)+grit*.009)/(.021+.049*age);
  if(q>5.||q< -10.) return vec2(0.);
  float a=smoothstep(.0,.052,age)*(1.-smoothstep(.064,.53,age));
  vec2 n=d/r;
  float fan=.6+.4*dot(n,normalize(vec2(speed,.54)));
  n+=vec2(-n.y,n.x)*speed*.18;
  return n*crest(q)*a*fan*(.21+.30*abs(speed));
}

// Surface displacement seen from above a curved segment of the spine.
vec2 flank(vec2 p, vec2 a, vec2 b, float phase, float L, float noise) {
  vec2 v=b-a;
  float along=dot(p-a,v)/max(dot(v,v),1.);
  if(along<-.56 || along>1.56) return vec2(0.);
  float k=phase+clamp(along,0.,1.)*.32;
  vec2 normal=normalize(vec2(v.y,-v.x)+vec2(.0001,0.));
  float across=dot(p-a,normal)/L;
  float weight=smoothstep(-.56,.32,along)*(1.-smoothstep(.68,1.56,along));
  float width=.158+.28*k+noise*(.004+k*.011);
  float lag=(abs(across)-width)/(.029+.036*k);
  return normal*sign(across)*weight*crest(lag)*(.56-.26*k);
}

// Moving caustics on the submerged skin. The two intersecting wave fields
// have different periods and directions so no grid scrolls with the fish.
float caustic(vec2 u,float t,float drift) {
  vec2 a=u*.046;
  a+=vec2(sin(a.y*.94+5.*t),cos(a.x*.63-4.*t))*.69;
  float w=sin(a.x+2.7*t+.42*drift)+.82*sin(a.y-3.2*t)+.64*cos(dot(a,vec2(.76,.67))+4.5*t);
  float line=envelope(w*6.8);
  return line*.57+.4*envelope(w*2.7)+.035*w;
}

// A transparent falling bead catches an inverted view of the card. The
// lower crescent narrows as the sphere meets its own reflection.
vec3 bead(vec2 q,vec2 at,vec2 s,float radius,vec3 under,float alpha) {
  float r2=dot(q,q);
  if(r2>=1.||alpha<=0.)return under;
  float z=sqrt(max(0.,1.-r2));
  vec2 lens=at-q*(radius*(1.85+1.4*z));
  vec3 c=texture(departing,clamp(lens/s,vec2(.001),vec2(.999))).rgb;
  float sun=dot(q-vec2(-.34,-.51),q-vec2(-.34,-.51));
  float rim=envelope((z-.24)*17.);
  float sky=smoothstep(.32,.68,q.y)*envelope((z-.51)*8.);
  float stripe=envelope((q.y+.73-.19*q.x)*26.)*smoothstep(.14,.81,-q.x);
  c=mix(c*1.14,vec3(.055,.185,.29),.23+.40*r2);
  c+=vec3(.55,.84,1.)*(.16*(1.-z)+.44*rim+.80*sky);
  c+=vec3(1.,.98,.91)*(envelope(83.*sun)*.94+stripe*.92);
  return mix(under,c,alpha*(1.-smoothstep(.91,1.,r2)));
}

// Match the bottom corners of an actual theme card. Never reveal a
// rectangular strip of the new wallpaper around a button.
float caption(vec2 p,vec4 box){
  vec2 q=abs(p-(box.xy+box.zw)*.5)-(box.zw-box.xy)*.5;
  float corner=p.y>box.w-9.?9.:0.;
  float sd=length(max(q+corner,vec2(0.)))+min(max(q.x,q.y)+corner,0.)-corner;
  return 1.-smoothstep(-.8,.7,sd);
}

// A thin, refractive crown splays at impact. A narrow, curved mound then
// rebounds, pinches off a second bead and drains. Local units are measured
// in radii of the incoming bead. Flight matches the secondary spray.
vec4 splash(vec2 p,vec4 layer,float dt,float grit){
  vec2 focus=centerScale.xy;
  float r=14.*stroke.z;
  vec2 v=(p-focus)/r;
  if(abs(v.x)>4.8||v.y>2.9||v.y< -4.4||dt<0.||dt>.58) return layer;
  vec2 n=vec2(0.);
  float a=0.;
  float spray=0.;
  if(dt<.245){
    float k=dt/.245;
    float base=.76+2.92*sqrt(k);
    float h=4.*k*(1.-k);
    vec2 l=vec2(v.x,v.y*2.85);
    float radius=length(l);
    vec2 side=l/max(.001,radius);
    float azimuth=atan(side.y,side.x+.00001);
    float teeth=sin(14.*azimuth+.31)+.35*sin(29.*azimuth);
    float face=(radius-base+.35*h+.036*grit)/(.46+h*.32);
    n+=side*crest(face)*(.45+.08*grit)*h;
    float width=base+.25*h;
    float shoulder=sqrt(max(0.,width*width-v.x*v.x))*.35;
    float sideHeight=shoulder-v.y;
    if(v.y<0.)sideHeight=min(sideHeight,-shoulder-v.y);
    float envelopeH=h*(.95+.14*teeth+.10*grit);
    float u=sideHeight/max(.001,envelopeH);
    float edge=(1.-smoothstep(.0,.28,abs(v.x)-width+.15)) * h;
    float wall=smoothstep(-.52,.38,u)*(1.-smoothstep(.79,1.14,u))*edge;
    n+=vec2(.34*v.x/width,-.27+.54*u+.058*grit)*wall;
    spray+=edge*envelope((u-.92)*12.)*(.46+.33*teeth+.18*grit);
    a=max(a,wall*.58);
  }
  float age=dt-.094;
  float flight=718./1520.;
  float pinch=flight*.285;
  float drain=smoothstep(pinch,pinch+.147,age);
  float z=max(0.,age*(359.-760.*age))/14.;
  float h=z*(1.-drain);
  if(h>.025){
    float along=-v.y/h;
    float k=clamp(along,0.,1.);
    float neck=1.-smoothstep(.064,pinch,age)*.48;
    float width=.28*neck+.98*square(1.-sqrt(k))+.22*(1.-k)+.018*grit;
    float x=(v.x-k*(.048*grit+.18*age))/width;
    float roll=1.-smoothstep(.76,1.04,abs(x));
    float column=roll*smoothstep(-.42,.12,along)*(1.-smoothstep(.94,1.07,along))*smoothstep(.0,.32,h);
    n+=vec2(x,.48-.74*k)*column;
    spray+=column*(.51*envelope((x+.41+.067*grit)*15.)+.27*envelope((x-.61)*19.));
    a=max(a,column*.93);
  }
  a=clamp(a+.49*length(n)+spray*.56,0.,1.);
  vec3 c=layer.rgb;
  float cover=layer.a;
  if(a>.001){
    vec2 uv=clamp((p+r*vec2(-1.6,.91)*n)/scene.xy,vec2(.001),vec2(.999));
    vec3 distorted=mix(texture(departing,uv).rgb,texture(arriving,uv).rgb,smoothstep(.0,.065,dt));
    vec3 sky=vec3(.11,.29,.39)+vec3(.28,.48,.56)*envelope(6.*(n.x+n.y-.32));
    vec3 body=mix(distorted,sky,.18+.31*length(n))+vec3(.7,.95,1.)*spray;
    c=clamp(body,0.,1.)*a+c*(1.-a);
    cover=a+cover*(1.-a);
  }
  if(age>0.&&age<flight){
    vec2 tip=focus+r*vec2(max(0.,age-pinch),-z);
    float size=r*(.69-.27*smoothstep(.0,pinch,age));
    vec2 q=(p-tip)/size;
    float blend=smoothstep(.0,.055,age)*(1.-smoothstep(.9,1.,dot(q,q)));
    vec3 bubble=bead(q,tip,scene.xy,size,vec3(0.),1.);
    c=c*(1.-blend)+bubble*blend;
    cover=cover+(1.-cover)*blend;
  }
  return vec4(c,cover);
}

float boxWeight(vec2 p, vec4 box, float feather) {
  vec2 d=max(box.xy-p,p-box.zw);
  return 1.-smoothstep(.0,feather,max(d.x,d.y));
}

void main() {
  vec2 p=FlutterFragCoord().xy;
  vec2 s=scene.xy, uv=p/s;
  float t=scene.z;
  float unit=centerScale.z;
  vec2 focus=centerScale.xy;
  vec2 u=(p-focus)/unit;
  // Intersecting small waves break up the reflection on the large swell.
  float longWave=sin(dot(u,vec2(.042,.065))+8.*t);
  float crossWave=sin(dot(u,vec2(-.028,.051))-5.5*t+longWave*.73);
  float grain=sin(dot(u,vec2(.18,.24))+longWave*1.9+crossWave+17.*t);
  float grit=.63*longWave+.41*crossWave+.24*grain;
  vec2 slope=vec2(0.);
  float f=0.;
  float wash=0.;
  float depth=0.;
  float glimmer=0.;
  float life=smoothstep(0.,.065,t)*(1.-smoothstep(.745,1.,t));
  if (scene.w < .5) {
    float L=centerScale.w;
    vec2 dir=normalize(nose-shoulder+vec2(.0,-.0001));
    vec2 side=vec2(dir.y,-dir.x);
    vec2 d=(p-nose)/L;
    vec2 local=vec2(dot(d,side),dot(d,dir));
    vec2 h=vec2(local.x*.93,(local.y+.119)*1.13);
    h.x*=1.+clamp(local.y,-.32,.18)*.9;
    float rad=max(length(h),.001);
    float face=(rad-.194-grit*.008-.009*sin(18.*t))/.035;
    vec2 spoke=(side*h.x+dir*h.y)/rad;
    float cap=smoothstep(-.87,.15,h.y/rad)*(1.-smoothstep(.27,.46,rad));
    slope+=spoke*crest(face)*cap*.64;
    slope+=flank(p,nose,shoulder,0.,L,grit)*smoothstep(-.08,.14,-local.y);
    slope+=flank(p,shoulder,midBody,.30,L,grit);
    slope+=flank(p,midBody,peduncle,.56,L,grit);
    vec2 flick=(p-mix(tail,peduncle,.19))/L;
    float tailDist=max(.001,length(flick));
    slope+=flick/tailDist*crest((tailDist-.122-.012*grit)/.033)*(.13+.28*abs(stroke.x));
    slope*=1.-.56*stroke.y;
    slope+=pulse(p,kickA,t-.205,impulse.x,grit,L);
    slope+=pulse(p,kickB,t-.350,impulse.y,grit,L);
    slope+=pulse(p,kickC,t-.495,impulse.z,grit,L);
    slope+=pulse(p,kickD,t-.640,impulse.w,grit,L);
    slope+=pulse(p,kickE,t-.785,lastKick,grit,L);
    float wing=length((p-midBody)/L);
    // Fine corrugations travel over the scales behind the leading wave.
    vec2 slip=vec2(crossWave+.43*grain,longWave+.64*grit);
    slope+=slip*envelope(wing*2.8)*.076;

    // The two scenes dissolve across a wide pool behind the swimmer.
    // Keep that diffuse change independent of the specular wave crests.
    float vertical=(p.y-nose.y)/s.y;
    float lateral=abs(p.x-mix(nose.x,tail.x,smoothstep(0.,.7,vertical)))/s.x;
    float opening=vertical+.066+smoothstep(.33,.79,t)*.86-1.42*lateral;
    float stirred=grit*.009+.028*sin(uv.y*9.+t*7.+uv.x*12.);
    f=smoothstep(-.16,.19,opening+stirred)*smoothstep(.0,.14,t);
    f=mix(f,1.,smoothstep(.63,.86,t));
    depth=.105*envelope(wing*2.7)+.16*envelope(rad*4.);
    wash=life*(.032*envelope(opening*5.)+.055*envelope(wing*2.2));
  } else if (scene.w < 1.5) {
    // View the pond at a low angle. The wave travels faster at impact
    // and spreads as it loses energy. Each following crest lags farther.
    vec2 aspect=vec2(1.,1.66);
    vec2 d=(p-focus)*aspect;
    float r=max(length(d),.001);
    float reach=length(max(focus,s-focus)*aspect);
    float dt=clamp((t-.205)/.582,0.,1.);
    float radius=reach*1.19*dt*(1.33-.33*dt);
    float width=unit*(9.5+30.*dt);
    float front=(r-radius)/width+.074*grit;
    float weight=smoothstep(.205,.237,t)*(1.-smoothstep(.60,.82,t));
    vec2 dir=d/r;
    float first=crest(front);
    float second=crest((front+6.6+dt*5.7)*1.35);
    float echo=(r/unit-610.*dt)/(7.+12.*dt);
    float rebound=(r/unit-370.*max(0.,dt-.206))/(5.+10.*dt);
    float secondary=crest(echo)*.3*smoothstep(.25,.36,t)+crest(rebound)*.24*smoothstep(.325,.39,t);
    slope=dir*((.53*first+.21*second)*weight+secondary);
    slope.y*=1.24;
    slope.x*=.8;
    f=smoothstep(-3.3,2.1,-front)*smoothstep(.205,.255,t);
    f=mix(f,1.,smoothstep(.655,.82,t));
    wash=.18*weight*envelope(front*.43);
    glimmer=weight*envelope((u.x+.12*u.y+5.*grit)*.013)*envelope(front*.16)*.76;
    float dtFall=(t-.205)*2.05;
    if (dtFall<0.) {
      vec2 at=focus+stroke.z*vec2(14.*dtFall,-14.+dtFall*(970.+760.*dtFall));
      float a=smoothstep(-.42,-.33,dtFall);
      vec3 c=texture(departing,uv).rgb;
      float radius=14.*stroke.z;
      float height=focus.y-at.y;
      vec2 shadow=(p-focus)*vec2(.66,2.)/radius;
      c*=1.-.47*envelope(dot(shadow,shadow))*envelope(height/54.);
      vec2 reflected=vec2(at.x,focus.y+.55*height);
      c=bead((p-reflected)*vec2(1.,-1.82)/radius,reflected,s,radius,c,.44*(1.-smoothstep(10.,85.,height/stroke.z)));
      c=bead((p-at)/radius,at,s,radius,c,a);
      float ctl=max(caption(p,oldCard),caption(p,selectedCard));
      float cover=1.-ctl*smoothstep(.89,1.05,length((p-at)/radius));
      fragColor=vec4(c*cover,cover);
      return;
    }
  } else {
    // A refracting swell above the moon jelly. Shafts share the surface
    // current and soften as they descend into the blue.
    float k=smoothstep(.028,.787,t);
    float x=(p.x-focus.x)/s.x;
    float tide=1.14-1.38*k;
    float power=4.*k*(1.-k);
    float phase=13.*x-7.9*t;
    float y=(uv.y-tide)-power*(.043*sin(phase)+.013*sin(2.4*phase+t*12.)-.17*envelope(16.*x*x));
    float face=-y*s.y/(18.*unit)+grit*.23;
    float spill=sin(21.*x+7.*t+.72*longWave)*power;
    face+=.68*spill;
    float rise=smoothstep(-6.,4.,-face);
    slope=vec2(.32*cos(phase)+.16*crossWave,1.)*(crest(face)*.78+.22*crest(1.37*face+6.+spill))*power;
    slope+=rise*vec2(longWave,crossWave)*.046*power;
    f=mix(rise,1.,smoothstep(.69,.85,t));
    float a=(uv.x-.49)/(1.+uv.y*.8)+.002*grit;
    float shafts=.44+.28*sin(28.*a+1.4*t)+.18*sin(63.*a-1.4*t)+.085*sin(132.*a+1.7*t);
    depth=life*rise*(.27+.14*uv.y);
    glimmer=life*rise*square(shafts)*square(1.-uv.y*.83)*2.65;
    float rays=sin(91.*a+2.53*t+longWave*.13)+sin(163.*a-3.4*t);
    glimmer*=.85+.11*rays;
    glimmer+=power*.14*envelope(face*.82)*smoothstep(.17,.74,grain);
    wash=power*.22*envelope(face*.38);
  }
  // Only the two changed card captions advance immediately. The settings
  // are legible through the wave and change with the surrounding scene.
  float controls=max(caption(p,oldCard),caption(p,selectedCard));
  float panel=boxWeight(p,toolbar,30.*unit);
  float rows=min(abs(p.y-captionRows.x)-captionRows.y,abs(p.y-captionRows.z)-captionRows.w);
  float calm=smoothstep(.0,22.*unit,rows)*(1.-panel);
  f=mix(f,1.,controls);
  slope*=life;
  float strength=length(slope);
  // Settled water is the live app underneath. Skip both texture fetches.
  bool animal=animalBox.z>0. && all(greaterThan(p,animalBox.xy)) && all(lessThan(p,animalBox.xy+animalBox.zw));
  float fall=2.05*(t-.205);
  bool impact=scene.w>.5 && scene.w<1.5 && fall>=0. && fall<.58 && length(p-focus)<77.*stroke.z;
  if(!animal && !impact && f>=.85 && strength+wash+glimmer<.0005){fragColor=vec4(0.);return;}
  vec2 normal=slope*(1.+.14*grit)+vec2(grain,crossWave)*.19*strength;
  vec2 lens=(.17+.83*calm)*(normal*11.85+vec2(grain,longWave)*strength*.96)*unit/s;
  // Outside the displacement field the new scene stays live.
  // Relay only visibly displaced pixels. No static second copy of the
  // wallpaper is retained over the moving scene in the still water.
  float glass=clamp(strength*2.55 + wash*1.45 + glimmer*.19,0.,1.)*life*(1.-controls*.98);
  f=smoothstep(.15,.85,f);
  float opacity=mix(1.,glass,f);
  if(!animal && !impact && opacity<.002){fragColor=vec4(0.);return;}
  vec2 coord=clamp(uv+lens,vec2(.001),vec2(.999));
  vec3 old=texture(departing,coord).rgb;
  vec3 next=texture(arriving,coord).rgb;
  vec3 rgb=mix(old,next,f*glass/max(opacity,.0001));
  if(animal){
    bool koi=scene.w<.5;
    float dive=koi?stroke.y:.57;
    // Refraction increases with depth. A small lapping wave crosses both
    // flanks at once, independently from the strokes of the caudal fin.
    vec2 offset=normal*(3.25+3.15*dive)+vec2(crossWave+.23*grain,longWave+.27*crossWave)*(.88+.56*dive);
    vec2 st=(p-animalBox.xy+unit*offset)/animalBox.zw;
    vec4 body=texture(swimmer,clamp(st,vec2(.0),vec2(1.)));
    float edge=min(min(st.x,1.-st.x),min(st.y,1.-st.y));
    body*=smoothstep(.0,.018,edge);
    if(body.a>.001){
      float pattern=caustic(u+unit*offset*1.1,t,grit);
      vec3 color=body.rgb;
      if(koi){
        float sun=pattern*(.66+.34*crossWave);
        vec3 pool=vec3(.043,.212,.274);
        color*=vec3(1.-.18*dive,1.-.076*dive,1.);
        color=mix(color,pool*body.a,.047+.21*dive);
        color*=(.957+.18*sun);
        color+=body.a*(vec3(.09,.148,.156)*sun+vec3(.024,.060,.079)*smoothstep(.1,.93,grit));
      }else{
        color*=vec3(.79,.94,.99)*(.87+pattern*.13+min(.34,glimmer*.88));
        color+=body.a*vec3(.021,.055,.098);
      }
      float total=body.a+opacity*(1.-body.a);
      rgb=(color+rgb*opacity*(1.-body.a))/total;
      opacity=total;
    }
  }
  if(!impact && opacity<.002){fragColor=vec4(0.);return;}
  float light=dot(normal,vec2(-.53,-.85));
  float fresnel=smoothstep(.03,1.1,strength);
  float cadence=clamp(.39+.53*grain-.23*longWave+.38*crossWave,.0,1.);
  float highlight=envelope((light-.435)*15.)*fresnel*cadence;
  float sparkle=envelope((light-.625+.22*grain)*36.)*envelope(normal.x*2.8)*fresnel*cadence;
  vec3 sheen=vec3(.115,.185,.21)*fresnel*(.59+.51*cadence)+vec3(.64,.83,.88)*highlight*.62
            +vec3(1.,.91,.73)*sparkle*1.04;
  vec3 shadow=vec3(.035,.145,.205);
  rgb=mix(rgb,shadow,clamp(depth*.56+wash*.9+fresnel*.41-light*.15,0.,.88));
  // Split the reflected light into a soft sky and isolated white glints
  // on the crests. The reflected field is stationary in world space.
  float reflection=envelope((light+.18+.093*crossWave)*8.)*fresnel;
  float flare=envelope((light-.51+.12*grain)*62.)*fresnel*cadence;
  rgb+=sheen+vec3(.175,.295,.33)*glimmer+vec3(.09,.24,.31)*wash;
  rgb+=vec3(.055,.122,.151)*reflection+vec3(.76,.91,.92)*flare*.74;
  vec4 surface=vec4(clamp(rgb,0.,1.)*opacity,opacity);
  if(impact)surface=splash(p,surface,fall,grit);
  fragColor=surface;
}