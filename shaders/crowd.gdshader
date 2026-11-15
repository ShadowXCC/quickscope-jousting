shader_type spatial;
// The crowd in the stands (M20): faceted spectators that bob and sway, rise and throw their arms
// up when something happens (decided at Start M20: "animated, sided"). All of it is a vertex
// shader on one MultiMesh, so a full stand costs one draw call and no bones.
//
// - Each instance's custom data: r is its phase, g how eager it is (some jump higher), b its side.
// - Their arms are the only geometry further than SHOULDER.z from the middle (tools/gen_art.gd
//   builds them so), and swing up about the shoulder by how excited the crowd is.
// - Excitement is one number for the whole crowd, set by ArenaStands from the crowd's reactions,
//   which every peer hears off the same replicated shots.
render_mode specular_disabled;

uniform vec3 albedo : source_color = vec3(0.5);
// 1 takes the instance's colour (their clothes); 0 the albedo (the hats).
uniform float clothed = 1.0;
uniform float excite = 0.0;
uniform vec3 shoulder = vec3(0.0, 1.34, 0.17);

global uniform float qsj_snow;
global uniform float qsj_wet;
global uniform vec4 qsj_snow_colour;

varying vec3 tint;
varying float up;

void vertex() {
	float phase = INSTANCE_CUSTOM.r * 6.2831;
	float eager = 0.6 + INSTANCE_CUSTOM.g * 0.8;
	float e = clamp(excite * eager, 0.0, 1.0);
	// Arms: swung out and up about the shoulder, further the more excited.
	float side = sign(VERTEX.z);
	if (abs(VERTEX.z) > shoulder.z + 0.003) {
		float wave = 0.12 * sin(TIME * 9.0 + phase) * e;
		float angle = side * (e * 2.7 + wave);
		vec2 p = vec2(VERTEX.z - side * shoulder.z, VERTEX.y - shoulder.y);
		float c = cos(angle);
		float s = sin(angle);
		p = vec2(c * p.x - s * p.y, s * p.x + c * p.y);
		VERTEX.z = p.x + side * shoulder.z;
		VERTEX.y = p.y + shoulder.y;
	}
	// Sat down when nothing is happening, on their feet and bouncing when it is.
	float sit = (1.0 - smoothstep(0.05, 0.35, e)) * 0.32;
	float bounce = e * abs(sin(TIME * (6.0 + INSTANCE_CUSTOM.g * 3.0) + phase)) * 0.22;
	float idle = sin(TIME * 1.3 + phase) * 0.015;
	VERTEX.y += bounce + idle - sit * step(0.4, VERTEX.y) * (VERTEX.y / 1.7);
	VERTEX.x += sin(TIME * 0.9 + phase * 1.3) * 0.02;
	tint = mix(albedo, COLOR.rgb, clothed);
	up = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz).y;
}

void fragment() {
	vec3 c = tint * mix(1.0, 0.70, qsj_wet);
	float lying = qsj_snow * smoothstep(0.45, 0.8, up) * 0.6;
	ALBEDO = mix(c, qsj_snow_colour.rgb, lying);
	ROUGHNESS = 0.9;
}
