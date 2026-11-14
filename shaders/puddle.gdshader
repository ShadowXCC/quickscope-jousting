shader_type spatial;
// A puddle on the field (M18), in rain and storms: dark water that throws back the sky at a low
// angle, with rings where the rain lands.
//
// [b]A reflection without reading the screen or a probe[/b], for the reason the scope overlay
// gives: on the Mobile renderer a screen copy is the expensive part. The arena reflects nothing
// (Daylight disables the reflected light), so the sky in a puddle is the horizon's colour, faded in
// by a Fresnel term - which is most of what a puddle looks like from the saddle anyway.
render_mode specular_disabled, cull_back;

uniform vec3 sky : source_color = vec3(0.6, 0.62, 0.64);
uniform float wet = 1.0;
uniform float raining = 0.0;

float ring(vec2 p, float t) {
	float r = length(p);
	return smoothstep(0.03, 0.0, abs(r - t * 0.45)) * (1.0 - t);
}

void fragment() {
	vec3 world = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fresnel = pow(1.0 - facing, 4.0);
	float ripples = 0.0;
	if (raining > 0.0) {
		for (int i = 0; i < 3; i++) {
			vec2 cell = floor(world.xz * 1.6 + float(i) * 0.37);
			float seed = fract(sin(dot(cell, vec2(12.9898, 78.233))) * 43758.5453);
			float t = fract(TIME * (0.9 + seed * 0.6) + seed);
			vec2 at = fract(world.xz * 1.6 + float(i) * 0.37) - 0.5;
			ripples += ring(at, t) * step(0.45, seed);
		}
	}
	// Dark water: a low sheen of sky, strongest at a grazing angle but never a white sheet - the
	// first build read as paper lying on the field from the saddle.
	ALBEDO = vec3(0.05, 0.05, 0.055);
	ROUGHNESS = 1.0;
	EMISSION = sky * (0.05 + 0.32 * fresnel) * wet + vec3(ripples * 0.12 * raining);
}
