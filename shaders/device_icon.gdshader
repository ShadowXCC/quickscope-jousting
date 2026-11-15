shader_type canvas_item;
// A knight's device as a menu icon (M19): THE ROLL, the reveal and CHOOSE KNIGHT. The same include
// draws it as the banner cloth does, on a heater shield in the lane's colour.

#include "res://shaders/device.gdshaderinc"

uniform int device = -1;
uniform vec3 lane : source_color = vec3(0.7, 0.2, 0.2);
// The shield's rim, and a field for a knight not yet met (decided at Start M19: hidden until met).
uniform vec4 rim : source_color = vec4(0.13, 0.11, 0.09, 1.0);
uniform bool hidden = false;

// A heater shield in the unit square: straight sides down to 55%, then curving to a point.
float shield(vec2 p) {
	vec2 q = vec2(abs(p.x - 0.5), p.y);
	if (q.y < 0.04 || q.x > 0.46) return 1.0;
	if (q.y < 0.55) return 0.0;
	float t = (q.y - 0.55) / 0.41;
	return q.x > 0.46 * sqrt(max(0.0, 1.0 - t * t)) ? 1.0 : 0.0;
}

void fragment() {
	vec2 p = UV;
	float outside = shield(p);
	float inner = shield(vec2(0.5, 0.5) + (p - vec2(0.5, 0.52)) / 0.86);
	if (outside > 0.5) {
		COLOR = vec4(0.0);
	} else if (inner > 0.5) {
		COLOR = rim;
	} else if (hidden) {
		COLOR = vec4(device_grey(vec3(0.35)), 1.0);
	} else {
		vec2 uv = vec2(0.5) + (p - vec2(0.5, 0.52)) / 0.86;
		COLOR = vec4(device_colour(device, uv, uv, lane), 1.0);
	}
}
