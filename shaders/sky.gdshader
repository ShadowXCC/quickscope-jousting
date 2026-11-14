shader_type sky;
// The generated sky (M17): a gradient, the sun and the moon, stars, and soft drifting cloud that
// thickens into overcast. Replaces ProceduralSkyMaterial, which drew a gradient and nothing else.
//
// [b]Its radiance work is kept off the frame.[/b] The arena takes its ambient light from a colour
// [Daylight] sets and reflects nothing (flat, rough, specular-free materials have nothing to
// reflect), so the radiance map this shader would otherwise feed is not read. The clouds drift
// only in the background pass: in the cubemap pass they hold still.
//
// Below the horizon the sky is the horizon's haze, so any ray that somehow escapes the land meets
// the same colour the fogged ground has - though the rim is there so that none does.

uniform vec3 top_colour : source_color = vec3(0.36, 0.47, 0.64);
uniform vec3 horizon_colour : source_color = vec3(0.72, 0.74, 0.70);
uniform vec3 below_colour : source_color = vec3(0.66, 0.68, 0.66);
// How high up the sky the horizon's colour reaches, as the height of a view direction.
uniform float horizon_reach = 0.42;

uniform vec3 sun_colour : source_color = vec3(1.0, 0.96, 0.88);
// How much of the sun shows (M18): 0 at night, when the one light is the moon and must not draw a
// sun disc where it stands, and under heavy cloud.
uniform float sun_strength = 1.0;
// A lightning flash, 0 to 1 (M18): the whole sky whitens, the clouds most of all.
uniform float flash = 0.0;
// The sun's angular radius in degrees, and how far its glow spreads.
uniform float sun_size = 0.8;
uniform float sun_glow = 0.22;

uniform vec3 moon_direction = vec3(0.3, 0.45, -0.84);
uniform vec3 moon_colour : source_color = vec3(0.86, 0.89, 0.95);
uniform float moon_size = 1.1;
uniform float moon_strength = 0.0;
uniform float star_strength = 0.0;

uniform vec3 cloud_colour : source_color = vec3(0.93, 0.93, 0.92);
uniform vec3 cloud_shade : source_color = vec3(0.64, 0.67, 0.71);
uniform float cloud_cover : hint_range(0.0, 1.0) = 0.38;
uniform float cloud_scale = 0.75;
uniform vec2 cloud_drift = vec2(0.0035, 0.0012);

// Dave Hoskins' hash without sine: stable at every scale, where a fract-of-a-product hash showed
// as straight-edged blocks in the clouds through the scope.
float hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	float total = 0.0;
	float amp = 0.55;
	for (int i = 0; i < 4; i++) {
		total += noise(p) * amp;
		p = p * 2.03 + vec2(17.1, 9.2);
		amp *= 0.5;
	}
	return total;
}

void sky() {
	vec3 d = normalize(EYEDIR);
	float h = d.y;
	vec3 col;
	if (h >= 0.0) {
		col = mix(horizon_colour, top_colour, smoothstep(0.0, horizon_reach, pow(h, 0.75)));
	} else {
		col = mix(horizon_colour, below_colour, smoothstep(0.0, 0.2, -h));
	}

	if (h > 0.0 && star_strength > 0.001) {
		vec2 cell = floor(vec2(atan(d.x, d.z), asin(h)) * 260.0);
		float star = step(0.9965, hash(cell)) * smoothstep(0.02, 0.2, h);
		col += vec3(star * star_strength);
	}

	if (moon_strength > 0.001) {
		float m = acos(clamp(dot(d, normalize(moon_direction)), -1.0, 1.0));
		float disc = 1.0 - smoothstep(radians(moon_size) * 0.8, radians(moon_size), m);
		col = mix(col, moon_colour, disc * moon_strength);
		col += moon_colour * exp(-m * 9.0) * 0.12 * moon_strength;
	}

	if (LIGHT0_ENABLED && sun_strength > 0.001) {
		float s = acos(clamp(dot(d, LIGHT0_DIRECTION), -1.0, 1.0));
		float disc = 1.0 - smoothstep(radians(sun_size) * 0.85, radians(sun_size), s);
		col += sun_colour * (disc * 3.0 + exp(-s * 5.0) * sun_glow) * sun_strength;
	}

	if (h > 0.0 && cloud_cover > 0.001) {
		vec2 uv = d.xz / (h + 0.12) * cloud_scale;
		vec2 drift = AT_CUBEMAP_PASS ? vec2(0.0) : cloud_drift * TIME;
		float n = fbm(uv + drift);
		float cover = smoothstep(1.0 - cloud_cover, 1.0 - cloud_cover + 0.32, n);
		cover *= smoothstep(0.0, 0.10, h);
		vec3 cloud = mix(cloud_shade, cloud_colour, smoothstep(0.35, 0.85, n));
		col = mix(col, cloud, cover * 0.92);
		col += vec3(0.80, 0.84, 0.95) * flash * cover * 0.9;
	}
	col = mix(col, vec3(0.78, 0.82, 0.92), flash * 0.35 * smoothstep(-0.05, 0.15, h));

	COLOR = col;
}
