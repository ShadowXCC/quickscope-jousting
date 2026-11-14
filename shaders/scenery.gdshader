shader_type spatial;
// Every generated prop on the ground (M18): the lists, the rails, the towers, the pavilions, the
// trees, the rocks and the landmarks. A flat colour, as MountView.flat drew them until M18, plus
// what the weather does to them.
//
// [b]The weather is four numbers for the whole world at once[/b] (project.godot's shader globals,
// set by Weather): how much snow lies, how wet it is, how hard the wind blows. One write moves
// every prop in the arena, which is what lets the endless mode roll a storm in without touching a
// material.
//
// - Snow lies on every face that looks up (decided at Start M18: every top, the lists and the
//   rails included), so a roof, a tree's shoulders and the coping of the lists go white and the
//   sides do not. The faces are flat-shaded, so each one is snowed or not, as it should be on
//   faceted art.
// - Wet darkens. Nothing here is shiny: the puddles carry the wet look.
// - Sway bends a surface by its height above its own foot, so a trunk's base never moves and a
//   canopy rocks. Per instance, by where it stands, so a wood does not sway in unison.
render_mode specular_disabled;

uniform vec3 albedo : source_color = vec3(0.5);
// How far this surface bends in the wind: 0 for stone and timber, about 1 for a canopy.
uniform float sway = 0.0;
// 1 lets snow lie on it.
uniform float snow_take = 1.0;

global uniform float qsj_snow;
global uniform float qsj_wet;
global uniform float qsj_wind;
global uniform vec4 qsj_snow_colour;

varying float up;

void vertex() {
	if (sway > 0.0 && qsj_wind > 0.0) {
		vec3 origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
		float phase = dot(origin.xz, vec2(0.13, 0.17));
		float h = max(VERTEX.y, 0.0);
		float gust = sin(TIME * (1.1 + qsj_wind * 1.4) + phase) * 0.65
			+ sin(TIME * 2.9 + phase * 1.7) * 0.35;
		float bend = gust * sway * qsj_wind * h * h * 0.006;
		VERTEX.x += bend;
		VERTEX.z += bend * 0.6;
	}
	up = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz).y;
}

void fragment() {
	vec3 c = albedo * mix(1.0, 0.70, qsj_wet);
	float lying = qsj_snow * snow_take * smoothstep(0.30, 0.62, up);
	ALBEDO = mix(c, qsj_snow_colour.rgb, lying);
	ROUGHNESS = 0.85;
}
