#version 460 core
#include <flutter/runtime_effect.glsl>
uniform vec2 uSize;
uniform float progress;
uniform float effectStrength;
uniform sampler2D uFrom;
uniform sampler2D uTo;
out vec4 fragColor;
#define ratio (uSize.x / uSize.y)
vec4 getFromColor(vec2 uv) { return texture(uFrom, vec2(uv.x, 1.0 - uv.y)); }
vec4 getToColor(vec2 uv) { return texture(uTo, vec2(uv.x, 1.0 - uv.y)); }
// Upstream e1e4bde9b4dad3cb7bdd7ed28e4b97f469d90448; parameters fixed at upstream defaults.
// Author: gre
// License: MIT
// Description: A soft-edged circle opens from the center to reveal the incoming image
// Tags: circle, iris, wipe
// @param Softness of the circle's edge
const float smoothness = 0.3;
// @param Open the circle; false closes it instead
const bool opening = true;

const vec2 center = vec2(0.5, 0.5);
const float SQRT_2 = 1.414213562373;

vec4 transition (vec2 uv) {
  float x = opening ? progress : 1.-progress;
  float m = smoothstep(-smoothness, 0.0, SQRT_2*distance(center, uv) - x*(1.+smoothness));
  return mix(getFromColor(uv), getToColor(uv), opening ? 1.-m : m);
}

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  vec2 sampleUv = vec2(uv.x, 1.0 - uv.y);
  fragColor = mix(mix(getFromColor(sampleUv), getToColor(sampleUv), progress),
      transition(sampleUv), effectStrength);
}
