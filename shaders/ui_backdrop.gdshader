shader_type canvas_item;
// Behind every menu page (M14, docs/UI_FLOW.md §1): the attract joust, blurred and dimmed, so
// the joust never stops but never competes with the text. Eight taps round a ring on a mip of the
// screen, which is a blur on any renderer whether or not the screen texture has mipmaps.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
// How far to dim towards the panel colour, 0..1. The main menu dims least.
uniform float dim : hint_range(0.0, 1.0) = 0.6;
uniform vec3 tint : source_color = vec3(0.07, 0.07, 0.09);
// Blur radius in pixels.
uniform float radius = 6.0;

void fragment() {
	vec2 px = SCREEN_PIXEL_SIZE * radius;
	vec3 sum = textureLod(screen_tex, SCREEN_UV, 2.0).rgb * 2.0;
	for (int i = 0; i < 8; i++) {
		float a = float(i) * 0.785398;
		sum += textureLod(screen_tex, SCREEN_UV + vec2(cos(a), sin(a)) * px, 2.0).rgb;
	}
	vec3 blurred = sum / 10.0;
	COLOR = vec4(mix(blurred, tint, dim), 1.0);
}
