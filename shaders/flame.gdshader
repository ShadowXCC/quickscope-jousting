shader_type spatial;
// A torch's flame (M18): a faceted teardrop, drawn as light rather than lit. It licks - the tip
// wanders and the whole flame breathes - on a phase of its own, so the torches down a rail do not
// flicker in step. The light it throws is an OmniLight3D beside it (Weather), which flickers on
// the same idea.
render_mode unshaded, blend_add, cull_disabled, shadows_disabled, depth_draw_never;

uniform vec3 colour : source_color = vec3(1.0, 0.62, 0.30);
// Added, not painted: much past 1 and the flame burns out to white.
uniform float strength = 1.25;
instance uniform float phase = 0.0;

varying float height;

void vertex() {
	height = clamp(VERTEX.y / 0.62, 0.0, 1.0);
	float t = TIME * 9.0 + phase;
	float lick = sin(t) * 0.6 + sin(t * 1.7 + 1.3) * 0.4;
	VERTEX.x += lick * 0.05 * height * height;
	VERTEX.z += cos(t * 1.3) * 0.04 * height * height;
	VERTEX.y *= 0.9 + 0.12 * sin(t * 0.8 + phase);
}

void fragment() {
	// Hotter, whiter at the root; thinning to nothing at the tip.
	vec3 c = mix(vec3(1.0, 0.86, 0.55), colour, smoothstep(0.0, 0.5, height));
	ALBEDO = c * strength * (1.0 - height * 0.7);
}
