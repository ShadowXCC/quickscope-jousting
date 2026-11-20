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

// The middle of the screen, which from M29 is where the round goes at every
// blend: the view is the rider's eye, scoped or not. Until then the riding view
// was an orbit 26 degrees off the shot line and this was moved to wherever the
// line crossed the screen. Kept as a uniform so a check can draw the reticle
// elsewhere and see it.
uniform vec2 centre = vec2(0.5);
// Draw in the rect's own UV rather than the screen's: the Crosshair page's
// preview, a small panel in a menu (M29).
uniform bool rect_uv = false;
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

// Weather on the glass (M18): drops in the rain, flakes in the snow. 0 is none, 1 the heaviest
// fall. Light enough never to block the reticle (decided at planning): faint, and kept off a
// clear disc round the aim point and off the reticle's own lines. Drawn as soft beads - a bright
// rim over a faint shade - so the overlay still never reads the screen.
uniform float drops : hint_range(0.0, 1.0) = 0.0;
uniform float flakes = 0.0;

// The crosshair at the hip (M29): a CoD-style cross at the centre, its gap
// opening with max(cone, sway) - the quantity the ring shows scoped - and
// dimmed while the rifle cannot fire. Sizes in fractions of screen height, from
// the player's Crosshair page. A second, with no rifle, gets a dot: lines = 0.
uniform vec4 xhair_colour : source_color = vec4(0.25, 0.98, 0.30, 1.0);
uniform float xhair_length = 0.012;
uniform float xhair_thickness = 0.002;
uniform float xhair_gap = 0.006;
uniform float xhair_lines = 1.0;
uniform float xhair_dot = 0.0;
uniform float xhair_outline = 1.0;
// The gap the cone and sway ask for, 0 for a static crosshair.
uniform float xhair_open = 0.0;
// 1 while the bolt cycles or the chamber is empty.
uniform float xhair_dim = 0.0;

// The view fading out (M29): a dead player's under Reduced flashing and shake.
uniform float view_fade : hint_range(0.0, 1.0) = 0.0;

// Hit marker: four ticks around the centre, faded out by whoever sets it.
uniform float hit_flash : hint_range(0.0, 1.0) = 0.0;
uniform vec4 hit_colour : source_color = vec4(1.0, 0.95, 0.6, 1.0);

float bead_hash(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

// One layer of beads on a grid of [cells] across the glass: each cell may hold one, which lands,
// sits and fades on its own clock. Returns (shade, rim).
vec2 beads(vec2 p, float cells, float t, float snow) {
    vec2 grid = p * cells;
    vec2 cell = floor(grid);
    vec2 in_cell = fract(grid) - 0.5;
    float seed = bead_hash(cell);
    if (seed > 0.38) {
        return vec2(0.0);
    }
    vec2 offset = vec2(bead_hash(cell + 7.1), bead_hash(cell + 3.7)) - 0.5;
    float life = fract(t * (0.12 + seed * 0.2) + seed * 9.0);
    float size = mix(0.10, 0.30, bead_hash(cell + 1.3)) * (snow > 0.5 ? 0.8 : 1.0);
    vec2 d = in_cell - offset * 0.5;
    // A drop runs a little as it ages; a flake does not.
    d.y -= (snow > 0.5 ? 0.0 : life * 0.12);
    float r = length(d) / size;
    float fade = smoothstep(0.0, 0.08, life) * (1.0 - smoothstep(0.7, 1.0, life));
    float body = (1.0 - smoothstep(0.75, 1.0, r)) * fade;
    float rim = smoothstep(0.55, 0.85, r) * (1.0 - smoothstep(0.85, 1.0, r)) * fade;
    return vec2(body, rim);
}

void fragment() {
    // Centred coordinates, corrected so a circle is a circle. The glass is a
    // tube in front of the eye, so it is measured from the middle of the screen
    // whatever the rifle is pointing at.
    vec2 suv = rect_uv ? UV : SCREEN_UV;
    vec2 p = suv - vec2(0.5);
    p.x *= aspect;
    float r = length(p);

    // The same, about the aim point: where the round goes.
    vec2 a = suv - centre;
    a.x *= aspect;
    float ra = length(a);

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
    float cross_h = step(abs(a.y), thickness) * step(gap, abs(a.x));
    float cross_v = step(abs(a.x), thickness) * step(gap, abs(a.y));

    // Mil dots down the vertical, for holding over at range: only below the
    // centre, which is the half a falling round needs.
    float dots = 0.0;
    for (int i = 1; i <= 4; i++) {
        dots += step(length(a - vec2(0.0, float(i) * 0.07)), 0.0045);
    }

    // The aiming point itself.
    float pip = step(ra, 0.0035);

    float marks = clamp(cross_h + cross_v + dots + pip, 0.0, 1.0) * on_glass;
    float dark = max(ring, outside);

    // How much glass is actually there to clip an aiming mark against. Riding,
    // none: the tube has not closed over the frame yet, and the aim point sits
    // well off the middle of the screen, which is precisely where that rim
    // falls - so clipping to it would cut away the hip marks for being where
    // the rifle is pointed.
    float clip = mix(1.0, 1.0 - outside, blend);

    // The cone ring, drawn as a band one line wide at its radius: on the glass
    // only from M29, fading in with it. At the hip the crosshair's gap shows it.
    float cone = 0.0;
    if (cone_radius > 0.0) {
        cone = (1.0 - smoothstep(0.0015, 0.0015 + edge, abs(ra - cone_radius))) * clip * blend;
    }

    // The crosshair (M29): four lines round the centre with a gap that opens
    // with the cone and the sway, and a dot if asked for. Faded out as the glass
    // reticle fades in, so only ever one of the two is drawn; the outline goes
    // under it, so it reads on the sky and on the sand.
    float xgap = max(xhair_gap, xhair_open);
    float xt = xhair_thickness * 0.5;
    float o = xhair_outline > 0.5 ? 0.0012 : 0.0;
    vec2 d2 = abs(a);
    float lines_in = (step(d2.y, xt) * step(xgap, d2.x) * step(d2.x, xgap + xhair_length)
        + step(d2.x, xt) * step(xgap, d2.y) * step(d2.y, xgap + xhair_length)) * xhair_lines;
    float lines_out = (step(d2.y, xt + o) * step(xgap - o, d2.x) * step(d2.x, xgap + xhair_length + o)
        + step(d2.x, xt + o) * step(xgap - o, d2.y) * step(d2.y, xgap + xhair_length + o)) * xhair_lines;
    float dot_r = max(xt, 0.0012);
    float dot_in = step(max(d2.x, d2.y), dot_r) * xhair_dot;
    float dot_out = step(max(d2.x, d2.y), dot_r + o) * xhair_dot;
    float show = (1.0 - blend) * mix(1.0, 0.35, xhair_dim);
    float x_in = clamp(lines_in + dot_in, 0.0, 1.0) * show;
    float x_out = clamp(lines_out + dot_out, 0.0, 1.0) * show * step(0.0001, o);

    // Hit marker: four diagonal ticks, sitting just outside the centre pip so
    // they confirm a hit without covering the next shot.
    float hit = 0.0;
    if (hit_flash > 0.0) {
        vec2 d = vec2(abs(a.x), abs(a.y));
        float along = (d.x + d.y) * 0.70710678;
        float across = abs(d.x - d.y) * 0.70710678;
        hit = step(across, 0.0024) * step(0.012, along) * step(along, 0.030);
    }

    vec3 rgb = mix(reticle_colour.rgb, surround_colour.rgb, dark);
    float alpha = max(dark, marks * reticle_colour.a) * blend;

    // The ring in its own light colour: on glass that has already darkened the
    // frame, the near-black reticle colour would lose it.
    rgb = mix(rgb, cone_colour.rgb, cone * cone_colour.a);
    alpha = max(alpha, cone * cone_colour.a);
    // The crosshair over everything but the hit marker: the outline, then the cross.
    rgb = mix(rgb, vec3(0.0), x_out * 0.85 * (1.0 - x_in));
    alpha = max(alpha, x_out * 0.85);
    rgb = mix(rgb, xhair_colour.rgb, x_in);
    alpha = max(alpha, x_in * xhair_colour.a);
    rgb = mix(rgb, hit_colour.rgb, hit * hit_flash);
    alpha = max(alpha, hit * hit_flash);

    // The weather on the glass: only on the glass, only scoped, and never on the reticle.
    if (drops > 0.001 && blend > 0.01) {
        vec2 b = beads(p, 9.0, TIME, flakes) + beads(p + 0.37, 15.0, TIME * 1.3, flakes) * 0.5;
        float clear_zone = smoothstep(0.05, 0.11, ra);
        float on = on_glass * clear_zone * (1.0 - marks) * blend * drops;
        vec3 bead_rgb = flakes > 0.5 ? vec3(0.93, 0.94, 0.97) : vec3(0.80, 0.84, 0.90);
        float bead_alpha = (flakes > 0.5 ? b.x * 0.22 : b.x * 0.04 + b.y * 0.12) * on;
        rgb = mix(rgb, bead_rgb, bead_alpha / max(alpha + bead_alpha, 0.0001));
        alpha = max(alpha, bead_alpha);
    }

    // A fall faded out: everything goes to black over it.
    rgb = mix(rgb, vec3(0.0), view_fade);
    alpha = max(alpha, view_fade);

    COLOR = vec4(rgb, alpha);
}
