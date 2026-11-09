shader_type spatial;

// One material for every camo, on the horse and on the rifle.
//
// THE PATTERN IS SAMPLED TRIPLANAR IN OBJECT SPACE, WHICH IS WHY THIS WORKS ON
// GREYBOX AT ALL. The horse is a CapsuleMesh and the rifle is two BoxMeshes
// (scenes/rider/mount.tscn, scenes/rider/seat.tscn); Godot's primitives have a
// UV layout, but it is one that stretches a pattern along the capsule's caps and
// breaks it at every box seam. Triplanar needs no UVs: the mask is sampled on
// three planes through the object and blended by the surface normal, so the
// paint follows the shape rather than the unwrap. It also means M11 can replace
// the meshes without re-authoring anything here.
//
// OBJECT SPACE RATHER THAN WORLD SPACE, AND THAT IS NOT INTERCHANGEABLE. A
// world-space pattern is fixed to the arena, so a galloping horse would slide
// through its own paint - the exact artefact that makes projected texturing look
// wrong on anything that moves. Object space rides with the mesh.
//
// THE MASK PICKS A BAND, IT DOES NOT TINT. Camo is flat shapes of colour, not a
// gradient, so the mask value is quantised into one of up to four palette
// entries. Interpolating between them would give a tie-dye, which is the one
// pattern this is not.
//
// Everything is one texture read per plane and no branches on screen-space data,
// which keeps it inside the Mobile renderer's budget on two viewports - see
// docs/DESIGN.md's Deck target.

// The mask. One channel is read; a seamless tiling noise is what ships.
uniform sampler2D pattern : filter_linear_mipmap, repeat_enable, hint_default_white;

// Up to four colours, darkest first by convention. Always four entries: a
// two-colour camo repeats its last, so every camo is the same upload.
uniform vec4 palette[4] : source_color;

// How many of them to band through, 2 to 4.
uniform int bands : hint_range(2, 4) = 4;

// Mask tiles per metre of object space. Larger is finer.
uniform float pattern_scale = 0.6;

// How much of the surface takes paint, 0 to 1.
//
// A UNIFORM TODAY AND A MASK CHANNEL AT M11. docs/DESIGN.md asks for the
// paintable surfaces to be marked in the model, so that one material serves
// every camo on both the horse and the rifle. The greybox has nothing to mark,
// so for now the decision is per mesh and made by the view: the horse and neck
// take paint, the banner never does, because the banner is the team's colour and
// the 500 m read depends on it. When real models arrive this becomes a channel
// read and nothing else changes.
uniform float paint : hint_range(0.0, 1.0) = 1.0;

// What the surface is when it is not painted: the flat colour the mesh had
// before M8. So paint = 0 is exactly the old look, not a dark approximation of
// it.
uniform vec4 base_colour : source_color = vec4(0.34, 0.33, 0.31, 1.0);

uniform float surface_roughness : hint_range(0.0, 1.0) = 0.85;

varying vec3 object_position;
varying vec3 object_normal;

void vertex() {
	object_position = VERTEX;
	object_normal = NORMAL;
}

void fragment() {
	// Blend weights from the normal. The fourth power is what makes the seams
	// between the three planes tight instead of a smeared third of the surface.
	vec3 weight = abs(normalize(object_normal));
	weight = weight * weight;
	weight = weight * weight;
	weight /= max(weight.x + weight.y + weight.z, 0.0001);

	vec3 p = object_position * pattern_scale;
	float mask = texture(pattern, p.yz).r * weight.x
		+ texture(pattern, p.xz).r * weight.y
		+ texture(pattern, p.xy).r * weight.z;

	int count = clamp(bands, 2, 4);
	int band = clamp(int(floor(mask * float(count))), 0, count - 1);

	// Unrolled rather than palette[band]. Dynamic indexing of a uniform array is
	// legal GLSL ES 3.0 and every driver this has been run on handles it, but
	// four compares cost nothing measurable and this shader has to come up on
	// whatever GPU a Deck-class machine has.
	vec3 camo = palette[0].rgb;
	if (band == 1) {
		camo = palette[1].rgb;
	} else if (band == 2) {
		camo = palette[2].rgb;
	} else if (band == 3) {
		camo = palette[3].rgb;
	}

	ALBEDO = mix(base_colour.rgb, camo, clamp(paint, 0.0, 1.0));
	ROUGHNESS = surface_roughness;
	// Flat-shaded art direction, matching MountView.flat(): the stylised look
	// has no speculars and the Mobile renderer need not compute any.
	SPECULAR = 0.0;
	METALLIC = 0.0;
}
