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
// Author: Gunnar Roth
// based on work from natewave
// License: MIT
// Description: A crossfade with glitchy, color-shifted blocks
// Tags: glitch, chromatic, blend
vec4 transition(vec2 p) {
  vec2 block = floor(p.xy / vec2(16));
  vec2 uv_noise = block / vec2(64);
  uv_noise += floor(vec2(progress) * vec2(1200.0, 3500.0)) / vec2(64);
  vec2 dist = progress > 0.0 ? (fract(uv_noise) - 0.5) * 0.3 *(1.0 -progress) : vec2(0.0);
  vec2 red = p + dist * 0.2;
  vec2 green = p + dist * .3;
  vec2 blue = p + dist * .5;

  return vec4(mix(getFromColor(red), getToColor(red), progress).r,mix(getFromColor(green), getToColor(green), progress).g,mix(getFromColor(blue), getToColor(blue), progress).b,1.0);
}


void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  vec2 sampleUv = vec2(uv.x, 1.0 - uv.y);
  fragColor = mix(mix(getFromColor(sampleUv), getToColor(sampleUv), progress),
      transition(sampleUv), effectStrength);
}
