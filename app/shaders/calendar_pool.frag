#include <flutter/runtime_effect.glsl>
uniform vec2 size;
uniform float gain;
uniform float time;
uniform float tilt;
uniform vec4 ripple0;
uniform vec4 ripple1;
uniform vec4 ripple2;
uniform vec4 ripple3;
uniform sampler2D uField;
out vec4 fragColor;

float light(vec2 p) {
  return texture(uField, fract((p - vec2(8.,19.)) * .1)).r;
}

vec2 wave(vec2 p, vec4 ring, inout vec2 lightDark) {
  if (ring.w <= 0.) return vec2(0.);
  vec2 ray = p - ring.xy;
  float d = length(ray);
  if (abs(d-ring.z)>58.) return vec2(0.);
  vec2 n = ray/(.01+d);
  float ax = dot(n,vec2(.46,.888));
  float twist = n.x*(3.-4.*n.x*n.x);
  float band = (d-ring.z + 1.6*twist + 1.04*n.y*n.x)/12.;
  float fade = ring.w / (1. + band*band*.67);
  float focus = .09 + .97*ax*ax;
  float rear = band + 1.23 + .19*n.x;
  lightDark.x += fade*focus*(.84/(1.+19.*band*band) + .68/(1.+42.*rear*rear));
  lightDark.y += fade*(.17+.83*abs(ax))/(1.+13.*(band+.39)*(band+.39));
  return ray * (fade * cos(2.25*band) * 5.8/(2.+d));
}

void main() {
  vec2 px = FlutterFragCoord().xy;
  vec2 shineShade = vec2(0.);
  vec2 bend = wave(px, ripple0, shineShade);
  bend += wave(px, ripple1, shineShade);
  bend += wave(px, ripple2, shineShade);
  bend += wave(px, ripple3, shineShade);
  vec2 p = (px - bend) * (7./size.x);
  p += vec2(tilt,-tilt) * (p.yx/7.-.5);
  p += .28 * sin(1.84*p.yx + vec2(.5,-.57)*time + .35*p.xy);
  p += .083 * cos(3.59*p.xy + 1.34*p.yx - .88*time);
  p += .05 * sin(4.92*p.yx + 1.65*p.xy + .77*time);
  float transmission = .60 + .19 * sin(3.1*p.y + .7*time) + .18 * cos(2.7*p.x - .5*time);
  float intensity = light(p + vec2(8.31,19.7)) * transmission
                    + light(p*1.55 + vec2(1.7,2.91)) * .18;
  float glint = shineShade.x*(.75+transmission*.51);
  float shade = min(.48,.32*shineShade.y);
  float shine = min(.88, gain*(intensity*(.78 + .50*px.y/size.y) + glint));
  vec3 tint = mix(vec3(.58,.86,1.),vec3(1.),smoothstep(.27,.50,gain));
  fragColor = vec4(shine*tint,shine) * (1.-shade) + vec4(.04,.16,.26,1.)*shade;
}
