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
// Author: mikolalysenko
// License: MIT
// Description: A crossfade with a gentle wavy distortion
// Tags: wave, blend

vec2 offset(float progress, float x, float theta) {
  float phase = progress*progress + progress + theta;
  float shifty = 0.03*progress*cos(10.0*(progress+x));
  return vec2(0, shifty);
}
vec4 transition(vec2 p) {
  return mix(getFromColor(p + offset(progress, p.x, 0.0)), getToColor(p + offset(1.0-progress, p.x, 3.14)), progress);
}

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  vec2 sampleUv = vec2(uv.x, 1.0 - uv.y);
  fragColor = mix(mix(getFromColor(sampleUv), getToColor(sampleUv), progress),
      transition(sampleUv), effectStrength);
}
