shader_type spatial;
// A mountain under its own haze (M17).
//
// The gameplay fog (density 0.0012) erases anything past 2 km, and the mountains stand 6-10 km
// out, so they opt out of it and carry this instead: a thinner haze tied to the horizon's colour,
// which [Daylight] sets through [method Vista.set_haze]. Their feet melt into it entirely, because
// they stand on the rim the land rises to inside the fog - a mountain whose foot was sharper than
// the fogged ground around it would show where one stops and the other begins.
render_mode specular_disabled, fog_disabled, cull_back;

uniform vec3 albedo : source_color = vec3(0.45, 0.46, 0.48);
uniform vec3 haze_colour : source_color = vec3(0.66, 0.70, 0.76);
uniform float haze_density = 0.00012;
// Metres of the mountain's own height, from its foot, that the haze takes to clear.
uniform float foot_fade = 420.0;

varying float foot;

void vertex() {
	// Object space: a mountain is authored standing on y = 0.
	foot = 1.0 - smoothstep(0.0, foot_fade, VERTEX.y);
}

void fragment() {
	float haze = 1.0 - exp(-length(VERTEX) * haze_density);
	haze = clamp(max(haze, foot), 0.0, 1.0);
	// Lit rock fading to an unlit haze: the haze is light scattered toward the eye, not a surface,
	// so it is emitted rather than shaded.
	ALBEDO = albedo * (1.0 - haze);
	EMISSION = haze_colour * haze;
	ROUGHNESS = 1.0;
}
