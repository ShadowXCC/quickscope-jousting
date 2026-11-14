shader_type spatial;
// The land (M18): Vista's faceted ground, coloured per facet, under the weather.
//
// [b]Two colours a facet, both worked out by Vista off the frame[/b]: its own (COLOR) and what it
// is under snow (CUSTOM0) - the landscape's winter palette, rock on the steep faces, and the lane a
// trodden track (decided at planning). The world's snow (a shader global) slides one into the
// other, so the endless mode can snow a land in without rebuilding it, and a match just sits at
// 0 or 1.
//
// Both are authored in sRGB, as every colour in this project is; a ShaderMaterial is handed vertex
// colours exactly as written, so they are brought to linear here. (StandardMaterial3D's
// vertex_color_is_srgb did the same for the M17 land, which drew half again too bright without it.)
render_mode specular_disabled;

global uniform float qsj_snow;
global uniform float qsj_wet;

varying vec3 winter;

vec3 to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}

void vertex() {
	winter = CUSTOM0.rgb;
}

void fragment() {
	vec3 own = to_linear(COLOR.rgb) * mix(1.0, 0.68, qsj_wet);
	ALBEDO = mix(own, to_linear(winter), qsj_snow);
	ROUGHNESS = 1.0;
}
