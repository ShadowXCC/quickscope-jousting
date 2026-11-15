// A knight's device (M19): one packed integer (see scripts/knights/heraldry.gd), drawn here for
// both the banner cloth (cloth.gdshader) and the menu icons (device_icon.gdshader).
//
//   bits 0-2 field · 3-6 charge · 7-8 tone · 9-10 placement
//
// [b]Only ever a muted tone of the lane colour[/b] (decided at planning): a darker or greyer red on
// red. Lane colour is the only saturated thing on screen, and the banner is what a team is read by
// at 500 m, so a device may take saturation away and never add any.
//
// Coordinates: [code]field_uv[/code] is the whole cloth, x across and y down, 0 to 1;
// [code]charge_uv[/code] is a square in which the charge's placement is measured.

// The two muted tones of [param lane]: darker, and greyer.
vec3 device_dark(vec3 lane) {
	return lane * 0.55;
}

vec3 device_grey(vec3 lane) {
	float l = dot(lane, vec3(0.299, 0.587, 0.114));
	return mix(lane, vec3(l), 0.7) * 0.8;
}

vec3 device_darkest(vec3 lane) {
	return lane * 0.34;
}

// Whether the division of the field puts [param p] on its second tincture.
bool device_divided(int field, vec2 p) {
	if (field == 1) return p.x > 0.5;                                  // per pale
	if (field == 2) return p.y > 0.5;                                  // per fess
	if (field == 3) return p.x > p.y;                                  // per bend
	if (field == 4) return p.x + p.y < 1.0;                            // per bend sinister
	if (field == 5) return (p.x > 0.5) != (p.y > 0.5);                 // quarterly
	if (field == 6) return p.y > 0.32 + abs(p.x - 0.5) * 0.9;          // per chevron
	if (field == 7) return abs(p.x - 0.5) > abs(p.y - 0.5);            // per saltire
	return false;
}

vec2 device_rot45(vec2 p) {
	return vec2(p.x + p.y, p.y - p.x) * 0.70710678;
}

// Whether [param p], in the charge's own -1..1 square, is inside charge [param charge].
bool device_charged(int charge, vec2 p) {
	float r = length(p);
	if (charge == 1) {                                                  // cross
		return (abs(p.x) < 0.22 && abs(p.y) < 0.9) || (abs(p.y) < 0.22 && abs(p.x) < 0.9);
	}
	if (charge == 2) {                                                  // saltire
		vec2 q = device_rot45(p);
		return (abs(q.x) < 0.18 && abs(q.y) < 0.95) || (abs(q.y) < 0.18 && abs(q.x) < 0.95);
	}
	if (charge == 3) {                                                  // a five-pointed star
		// Folded into one half-point: inside if on the origin's side of the edge from the tip
		// (0.92 out) to the notch (0.38 out, half a point round).
		float k = 6.2831853 / 5.0;
		float a = atan(p.x, -p.y);
		float m = abs(mod(a + k * 0.5, k) - k * 0.5);
		vec2 q = r * vec2(cos(m), sin(m));
		vec2 tip = vec2(0.92, 0.0);
		vec2 e = 0.38 * vec2(cos(k * 0.5), sin(k * 0.5)) - tip;
		vec2 w = q - tip;
		return e.x * w.y - e.y * w.x >= 0.0;
	}
	if (charge == 4) {                                                  // crescent
		return r < 0.78 && length(p - vec2(0.0, -0.32)) > 0.66;
	}
	if (charge == 5) {                                                  // roundel
		return r < 0.68;
	}
	if (charge == 6) {                                                  // lozenge
		return abs(p.x) * 1.35 + abs(p.y) < 0.92;
	}
	if (charge == 7) {                                                  // chevron
		return abs(p.y - 0.15 + abs(p.x) * 0.95) < 0.2 && abs(p.x) < 0.88;
	}
	if (charge == 8) {                                                  // annulet
		return r > 0.44 && r < 0.74;
	}
	if (charge == 9) {                                                  // crosshair
		bool ring = r > 0.58 && r < 0.72;
		bool hairs = (abs(p.x) < 0.07 && abs(p.y) > 0.22 && abs(p.y) < 0.95)
			|| (abs(p.y) < 0.07 && abs(p.x) > 0.22 && abs(p.x) < 0.95);
		return ring || hairs || r < 0.09;
	}
	if (charge == 10) {                                                 // hitmarker
		vec2 q = device_rot45(p);
		return (abs(q.x) < 0.1 && abs(q.y) > 0.3 && abs(q.y) < 0.9)
			|| (abs(q.y) < 0.1 && abs(q.x) > 0.3 && abs(q.x) < 0.9);
	}
	if (charge == 11) {                                                 // skull
		bool head = length(p - vec2(0.0, -0.16)) < 0.6 || (abs(p.x) < 0.36 && p.y > 0.1 && p.y < 0.72);
		bool eyes = length(vec2(abs(p.x) - 0.25, p.y + 0.08)) < 0.17;
		bool nose = p.y > 0.14 && p.y < 0.32 && abs(p.x) < (p.y - 0.14) * 0.5;
		bool teeth = p.y > 0.5 && abs(mod(p.x + 0.36, 0.18) - 0.09) < 0.025;
		return head && !eyes && !nose && !teeth;
	}
	if (charge == 12) {                                                 // crown
		bool band = abs(p.x) < 0.78 && p.y > 0.28 && p.y < 0.6;
		bool points = p.y <= 0.3 && abs(p.x) < 0.78 && (
			p.y > -0.62 + abs(p.x + 0.56) * 2.6
			|| p.y > -0.78 + abs(p.x) * 2.6
			|| p.y > -0.62 + abs(p.x - 0.56) * 2.6);
		return band || points;
	}
	return false;
}

// The colour of [param device] at a point, on a cloth of [param lane]. A device below zero is no
// device: the lane colour alone.
vec3 device_colour(int device, vec2 field_uv, vec2 charge_uv, vec3 lane) {
	if (device < 0) {
		return lane;
	}
	int field = device & 7;
	int charge = (device >> 3) & 15;
	int tone = (device >> 7) & 3;
	int placement = (device >> 9) & 3;

	vec3 second = (tone == 1 || tone == 3) ? device_grey(lane) : device_dark(lane);
	vec3 mark = tone == 0 ? device_grey(lane) : (tone == 1 ? device_dark(lane) : device_darkest(lane));

	vec3 c = device_divided(field, field_uv) ? second : lane;

	vec2 centre = vec2(0.5, 0.5);
	float size = 0.3;
	if (placement == 1) { size = 0.4; }
	if (placement == 2) { centre = vec2(0.5, 0.27); size = 0.21; }
	if (placement == 3) { centre = vec2(0.5, 0.72); size = 0.22; }
	vec2 p = (charge_uv - centre) / size;
	if (charge > 0 && abs(p.x) <= 1.0 && abs(p.y) <= 1.0 && device_charged(charge, p)) {
		c = mark;
	}
	return c;
}
