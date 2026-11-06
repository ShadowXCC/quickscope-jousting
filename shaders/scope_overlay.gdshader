shader_type canvas_item;
// The scope picture: a black surround, a bright ring and a mil-dot reticle.
//
// One full-screen pass drawn over the rendered frame, which is what
// docs/DESIGN.md asks for ("FOV zoom + overlay shader, single render pass").
// The alternative - rendering the scoped view into a second viewport and
// compositing it - doubles the scene cost, and with two-viewport splitscreen
// already in the plan (M6) that is a budget this game does not have.
//
// It never reads the screen. Everything is written out as colour plus alpha and
// composited by ordinary blending, so there is no screen-texture copy, which on
// the Mobile renderer is the expensive part of an overlay rather than the maths.
// Everything here is a function of distance from the centre: a few ALU
// operations a pixel and no texture reads at all.

// Scope progress, 0 riding to 1 fully scoped. The surround closes down over the
// frame as the rifle comes up, so a half-raised rifle looks half-raised.
uniform float blend : hint_range(0.0, 1.0) = 0.0;
// Radius of the clear glass, as a fraction of screen height.
uniform float scope_radius : hint_range(0.1, 1.0) = 0.42;
// Width of the dark ring bounding the glass.
uniform float ring_width : hint_range(0.0, 0.2) = 0.012;
// Width over height, so the glass stays round on any window and on a Deck.
uniform float aspect = 1.6;
uniform vec4 reticle_colour : source_color = vec4(0.03, 0.04, 0.03, 1.0);
uniform vec4 surround_colour : source_color = vec4(0.0, 0.0, 0.0, 1.0);

// The spread cone, as a ring at the radius a shot could land inside - the
// accuracy curve, drawn. It is wide at the hip, closes as the rifle comes up
// and vanishes at the snap window, which is the whole mechanic made visible
// instead of something a player has to be told about. In fractions of screen
// height; 0 hides it. Drawn independently of `blend`, because the cone matters
// most at the hip, where the surround is not there yet.
uniform float cone_radius = 0.0;
uniform vec4 cone_colour : source_color = vec4(0.95, 0.93, 0.85, 0.5);

// Hit marker: four ticks around the centre, faded out by whoever sets it.
uniform float hit_flash : hint_range(0.0, 1.0) = 0.0;
uniform vec4 hit_colour : source_color = vec4(1.0, 0.95, 0.6, 1.0);

void fragment() {
    // Centred coordinates, corrected so a circle is a circle.
    vec2 p = SCREEN_UV - vec2(0.5);
    p.x *= aspect;
    float r = length(p);

    float clear_radius = scope_radius - ring_width;
    // A pixel of softness, so the rim does not crawl as the camera moves.
    float edge = max(fwidth(r), 0.0005) * 1.5;
    float outside = smoothstep(scope_radius, scope_radius + edge, r);
    float ring = smoothstep(clear_radius, clear_radius + edge, r) * (1.0 - outside);
    float on_glass = step(r, clear_radius);

    // Crosshair: a fine cross stopping short of the centre, so the target is
    // never hidden by the thing used to aim at it.
    float thickness = 0.0016;
    float gap = 0.022;
    float cross_h = step(abs(p.y), thickness) * step(gap, abs(p.x));
    float cross_v = step(abs(p.x), thickness) * step(gap, abs(p.y));

    // Mil dots down the vertical, for holding over at range: only below the
    // centre, which is the half a falling round needs.
    float dots = 0.0;
    for (int i = 1; i <= 4; i++) {
        dots += step(length(p - vec2(0.0, float(i) * 0.07)), 0.0045);
    }

    // The aiming point itself.
    float pip = step(r, 0.0035);

    float marks = clamp(cross_h + cross_v + dots + pip, 0.0, 1.0) * on_glass;
    float dark = max(ring, outside);

    // The cone ring, drawn as a band one line wide at its radius.
    float cone = 0.0;
    if (cone_radius > 0.0) {
        cone = (1.0 - smoothstep(0.0015, 0.0015 + edge, abs(r - cone_radius))) * (1.0 - outside);
    }

    // Hit marker: four diagonal ticks, sitting just outside the centre pip so
    // they confirm a hit without covering the next shot.
    float hit = 0.0;
    if (hit_flash > 0.0) {
        vec2 d = vec2(abs(p.x), abs(p.y));
        float along = (d.x + d.y) * 0.70710678;
        float across = abs(d.x - d.y) * 0.70710678;
        hit = step(across, 0.0024) * step(0.012, along) * step(along, 0.030);
    }

    vec3 rgb = mix(reticle_colour.rgb, surround_colour.rgb, dark);
    float alpha = max(dark, marks * reticle_colour.a) * blend;

    rgb = mix(rgb, cone_colour.rgb, cone * cone_colour.a);
    alpha = max(alpha, cone * cone_colour.a);
    rgb = mix(rgb, hit_colour.rgb, hit * hit_flash);
    alpha = max(alpha, hit * hit_flash);

    COLOR = vec4(rgb, alpha);
}
