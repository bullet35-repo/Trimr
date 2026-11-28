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
// License: MIT
// Author: Sergey Kosarevsky
// Description: Both images swirl around the center while crossfading
// Tags: swirl, rotate, blend
// ( http://www.linderdaum.com )
// ported by gre from https://gist.github.com/corporateshark/cacfedb8cca0f5ce3f7c

vec4 transition(vec2 UV)
{
	float Radius = 1.0;

	float T = progress;

	UV -= vec2( 0.5, 0.5 );

	float Dist = length(UV);

	if ( Dist < Radius )
	{
		float Percent = (Radius - Dist) / Radius;
		float A = ( T <= 0.5 ) ? mix( 0.0, 1.0, T/0.5 ) : mix( 1.0, 0.0, (T-0.5)/0.5 );
		float Theta = Percent * Percent * A * 8.0 * 3.14159;
		float S = sin( Theta );
		float C = cos( Theta );
		UV = vec2( dot(UV, vec2(C, -S)), dot(UV, vec2(S, C)) );
	}
	UV += vec2( 0.5, 0.5 );

	vec4 C0 = getFromColor(UV);
	vec4 C1 = getToColor(UV);

	return mix( C0, C1, T );
}

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  vec2 sampleUv = vec2(uv.x, 1.0 - uv.y);
  fragColor = mix(mix(getFromColor(sampleUv), getToColor(sampleUv), progress),
      transition(sampleUv), effectStrength);
}
