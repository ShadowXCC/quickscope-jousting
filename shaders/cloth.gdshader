shader_type spatial;
// The heraldry (M18): a rider's banner and the pennants down the rails, in a lane's colour.
//
// [b]At night the lane colour glows[/b] (decided at planning: "banners and pennants glow in their
// lane colour"), so the one thing a rider is spotted by at 500 m is the brightest thing on the
// field after dark rather than the first thing the dark takes. The glow is emitted in the lane's
// own hue, so the palette rule - lane colour is the only saturated thing on screen - only gets
// truer.
//
// [b]It flutters in the wind[/b], harder in a storm, bending by distance from the pole so the pole
// itself stays still. Never in the shape: the banner is the silhouette the 500 m read is made of,
// and it moves by tens of centimetres at most.
render_mode specular_disabled;

uniform vec3 albedo : source_color = vec3(0.7, 0.2, 0.2);
uniform float flutter = 1.0;

// A knight's device on a rider's banner (M19), or -1 for none: people's banners and the pennants
// stay plain. See device.gdshaderinc.
#include "res://shaders/device.gdshaderinc"
uniform int device = -1;
// The banner's cloth in metres, across and up (DressingSpec.BANNER_WIDTH, BANNER_DROP), so a
// point on either of its two crossed panels knows where on the cloth it is.
uniform vec2 cloth_size = vec2(0.72, 2.6);
varying vec2 cloth_uv;

global uniform float qsj_wind;
global uniform float qsj_glow;

// How bright the glow is at its fullest, as a multiple of the lane colour.
const float GLOW = 1.35;

void vertex() {
	if (device >= 0) {
		// Across: the first panel runs along z, the second along x (tools/gen_art.gd's banner).
		// Down: from the top of the cloth. Read before the flutter moves anything.
		float across = abs(NORMAL.x) > abs(NORMAL.z) ? VERTEX.z / cloth_size.x
			: VERTEX.x / cloth_size.x + 0.5;
		cloth_uv = vec2(across, 1.0 - VERTEX.y / cloth_size.y);
	}
	if (qsj_wind > 0.0 && flutter > 0.0) {
		vec3 origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
		float reach = length(VERTEX.xz);
		float phase = dot(origin.xz, vec2(0.21, 0.11)) + reach * 2.4;
		float wave = sin(TIME * (2.2 + qsj_wind * 3.0) - phase);
		float amount = wave * reach * qsj_wind * flutter * 0.10;
		VERTEX.x += amount * 0.4;
		VERTEX.z += amount;
	}
}

void fragment() {
	vec3 colour = albedo;
	if (device >= 0) {
		// The field over the whole cloth; the charge in the square at the top of it.
		vec2 square = vec2(cloth_uv.x, cloth_uv.y * cloth_size.y / cloth_size.x);
		colour = device_colour(device, cloth_uv, square, albedo);
	}
	ALBEDO = colour;
	ROUGHNESS = 0.85;
	EMISSION = colour * qsj_glow * GLOW;
}
