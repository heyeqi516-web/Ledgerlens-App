#include <flutter/runtime_effect.glsl>
uniform float side;
out vec4 fragColor;
// Stable cell centres. The slow current bends their boundaries into arcs.
// Use a second focus at another scale so there is no tiled grid of lines.
vec2 seed(vec2 cell) {
  vec3 h = fract(cell.xyx * vec3(.1031,.1030,.0973));
  h += dot(h, h.yzx + 33.33);
  return fract((h.xx + h.yz) * h.zy);
}

float light(vec2 p) {
  vec2 id = floor(p);
  vec2 f = fract(p);
  float a = 9.;
  float b = 9.;
  for (int j = -1; j <= 1; ++j) {
    for (int i = -1; i <= 1; ++i) {
      vec2 v = vec2(float(i),float(j));
      vec2 d = v + .11 + .78 * seed(mod(id + v, 10.0) + vec2(8.,19.)) - f;
      float dist = dot(d,d);
      b = min(b, max(a,dist));
      a = min(a,dist);
    }
  }
  float edge = (b-a);
  return .50 / (1.+800.*edge*edge) + .32 / (1.+100.*edge*edge);
}

void main() {
  float value = light(FlutterFragCoord().xy * (10. / side));
  fragColor = vec4(value, value, value, 1.);
}
