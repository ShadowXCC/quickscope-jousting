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

global uniform float qsj_wind;
global uniform float qsj_glow;

// How bright the glow is at its fullest, as a multiple of the lane colour.
const float GLOW = 1.35;

void vertex() {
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
	ALBEDO = albedo;
	ROUGHNESS = 0.85;
	EMISSION = albedo * qsj_glow * GLOW;
}
