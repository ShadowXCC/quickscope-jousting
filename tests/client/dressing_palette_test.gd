extends GdUnitTestSuite
## The tournament ground is desaturated, and lane colour is not (M13).
##
## [b]M13's done-when is a claim about every colour in the build at once.[/b]
## docs/DESIGN.md asks that "the scenery is desaturated enough that lane colour
## is the only saturated thing on screen" - which is not a thing a comment next
## to one palette can keep true, because the next prop or the next sky tweak is
## written somewhere else by somebody who never read it. So the rule is a
## measurement over all three tables: [constant DressingSpec.PALETTE],
## [constant ArenaBuilder.COLOURS], and the sky and fog the arena is lit by.
##
## [b]Why saturation and not brightness.[/b] The whole read of this game is a
## silhouette at 400-500 m, and what tells a rider from the ground it is riding
## over is hue, not value: the turf and the stone are allowed to be light or
## dark, and a 20 px rider is found by being the only thing on screen carrying
## colour. A bright grey arena is fine. A green one competes.
##
## [b]Two exemptions, both stated rather than quietly skipped.[/b] Lane colour is
## the thing that is supposed to be saturated and is asserted from the other
## side, against [constant DressingSpec.LANE_FLOOR]. The practice dummies are
## not scenery: a dummy exists to be found at a known range in a training mode,
## so [ArenaBuilder] paints it to be found, and holding a target to a ceiling
## meant for the ground it stands on would be reading the rule backwards.


func test_every_prop_colour_is_desaturated() -> void:
	for name: String in DressingSpec.scenery_colours():
		var colour := DressingSpec.scenery_colours()[name] as Color
		assert_float(colour.s).override_failure_message(
			"%s carries %.2f of saturation, over the %.2f the ground is held to"
			% [name, colour.s, DressingSpec.SCENERY_CEILING]) \
			.is_less_equal(DressingSpec.SCENERY_CEILING)


func test_every_solid_in_the_arena_is_desaturated() -> void:
	# The turf, the stone of the lists and the outer rails: the three largest
	# areas of colour on screen by a wide margin.
	for id: StringName in ArenaBuilder.COLOURS:
		var colour := ArenaBuilder.COLOURS[id] as Color
		assert_float(colour.s).override_failure_message(
			"%s carries %.2f of saturation" % [id, colour.s]) \
			.is_less_equal(DressingSpec.SCENERY_CEILING)


func test_the_range_posts_are_desaturated() -> void:
	for shade: float in ArenaBuilder.MARKER_SHADES:
		assert_float(ArenaBuilder.marker_colour(shade).s) \
			.is_less_equal(DressingSpec.SCENERY_CEILING)


func test_the_sky_and_the_fog_stay_under_their_own_ceiling() -> void:
	# A looser ceiling than the ground's, and the reason is in
	# DressingSpec.SKY_CEILING: the sky is behind everything rather than on it.
	for sky: Array in [
			["sky_top", ArenaBuilder.SKY_TOP],
			["sky_horizon", ArenaBuilder.SKY_HORIZON],
			["ground_bottom", ArenaBuilder.SKY_GROUND_BOTTOM],
			["ground_horizon", ArenaBuilder.SKY_GROUND_HORIZON],
			["fog", ArenaBuilder.FOG]]:
		var colour := sky[1] as Color
		assert_float(colour.s).override_failure_message(
			"%s carries %.2f of saturation" % [sky[0], colour.s]) \
			.is_less_equal(DressingSpec.SKY_CEILING)


## The wider world (M17): every landscape's ground, farmland, rock, snow and winter, under the
## same ceiling as the tournament's own - the world just got a great deal bigger, and every square
## metre of it competes with the lanes the same way.
func test_every_landscape_is_desaturated() -> void:
	for key: StringName in WorldPick.LANDSCAPES:
		var colours := LandscapeParams.preset(key).colours()
		for name: String in colours:
			var colour := colours[name] as Color
			assert_float(colour.s).override_failure_message(
				"%s.%s carries %.2f of saturation" % [key, name, colour.s]) \
				.is_less_equal(DressingSpec.SCENERY_CEILING)
	assert_float(Vista.ROAD.s).is_less_equal(DressingSpec.SCENERY_CEILING)


## The generated sky and its air (M17), under the sky's ceiling. Dawn and dusk may pass it from
## M18 (decided at v0.16.3); noon may not.
func test_the_daylight_stays_under_the_sky_ceiling() -> void:
	var colours := Daylight.colours()
	for name: String in colours:
		var colour := colours[name] as Color
		assert_float(colour.s).override_failure_message(
			"%s carries %.2f of saturation" % [name, colour.s]) \
			.is_less_equal(DressingSpec.SKY_CEILING)


func test_lane_colour_is_the_saturated_thing() -> void:
	# The other half of the claim, and the half that would otherwise be satisfied
	# by painting everything grey including the riders.
	for lane: int in [RailsPath.LANE_A, RailsPath.LANE_B]:
		var colour := MountView.colour_of(lane)
		assert_float(colour.s).override_failure_message(
			"lane %s carries only %.2f of saturation, under the %.2f that makes it"
			% [RailsPath.lane_name(lane), colour.s, DressingSpec.LANE_FLOOR]) \
			.is_greater_equal(DressingSpec.LANE_FLOOR)


## The colour-blind pair (M14) is held to the same floor: orange against blue is still the only
## saturated thing on screen, or the setting would trade one read for another.
func test_the_colour_blind_lanes_clear_the_same_floor() -> void:
	for lane: int in [RailsPath.LANE_A, RailsPath.LANE_B]:
		var colour: Color = MountView.COLOUR_BLIND_LANES[lane]
		assert_float(colour.s).override_failure_message(
			"colour-blind lane %s carries only %.2f of saturation" % [RailsPath.lane_name(lane), colour.s]) \
			.is_greater_equal(DressingSpec.LANE_FLOOR)
	# And the switch is the one every lane colour goes through.
	MountView.colour_blind = true
	assert_object(MountView.colour_of(RailsPath.LANE_A)).is_equal(MountView.COLOUR_BLIND_LANES[RailsPath.LANE_A])
	MountView.colour_blind = false
	assert_object(MountView.colour_of(RailsPath.LANE_A)).is_equal(MountView.LANE_COLOURS[RailsPath.LANE_A])
	# Two hues a colour-blind eye tells apart: a quarter turn of the wheel at least.
	var a: Color = MountView.COLOUR_BLIND_LANES[RailsPath.LANE_A]
	var b: Color = MountView.COLOUR_BLIND_LANES[RailsPath.LANE_B]
	assert_float(absf(a.h - b.h)).is_greater(0.25)


func test_the_gap_between_the_two_is_a_stated_margin() -> void:
	# [b]Both ceilings being met separately is not the claim.[/b] Two tables that
	# each pass their own number could still sit 0.01 apart, at which point
	# "the only saturated thing on screen" is false while every other test here
	# is green. The margin is what makes it a difference rather than two limits.
	assert_float(DressingSpec.LANE_FLOOR - DressingSpec.SCENERY_CEILING) \
		.is_greater_equal(0.20)
	assert_float(DressingSpec.LANE_FLOOR - DressingSpec.SKY_CEILING) \
		.is_greater_equal(0.10)


func test_every_prop_has_a_colour_or_is_painted_by_a_lane() -> void:
	# A prop missing from the palette draws in whatever the engine's default
	# material is, which is a white tree. The two that are deliberately absent
	# are the cloth: a pennant and a banner are painted the colour of a lane by
	# the node that hangs them.
	var lane_painted: Array[StringName] = [DressingSpec.PENNANT, DressingSpec.BANNER]
	for part: StringName in DressingSpec.DRESSING_PARTS:
		if lane_painted.has(part):
			assert_bool(DressingSpec.PALETTE.has(part)).override_failure_message(
				"%s is painted by a lane and must carry no colour of its own" % part) \
				.is_false()
			continue
		assert_bool(DressingSpec.PALETTE.has(part)).override_failure_message(
			"%s has no colour and would draw white" % part).is_true()


func test_every_prop_declares_the_box_its_placement_expects() -> void:
	# The generator measures what it built against this (see
	# tools/gen_art.gd _save_prop), so a prop with no entry is a prop with no
	# fit discipline at all - and would fail with a missing-key error rather
	# than an explanation.
	for part: StringName in DressingSpec.DRESSING_PARTS:
		assert_bool(DressingSpec.EXTENTS.has(part)).override_failure_message(
			"%s declares no extents" % part).is_true()
		var box := DressingSpec.EXTENTS[part] as Vector3
		for axis in 3:
			assert_float(box[axis]).override_failure_message(
				"%s has no size on axis %d" % [part, axis]).is_greater(0.0)


func test_the_pavilions_stand_clear_of_the_lane() -> void:
	var layout: ArenaLayout = load("res://resources/tuning/arena_layout.tres")
	var half := layout.lane_length * 0.5
	var tents := DressingSpec.pavilions(half, layout.lane_width)
	assert_int(tents.size()).is_equal(4)
	for tent in tents:
		# Outside the rail, inside the drawn ground, and behind the line a pass
		# starts on. A tent in the corridor would be in the one place a rider
		# looks.
		assert_float(absf(tent.x)).is_greater(layout.lane_width)
		# Inside the near wood's band, which is where the tents have stood since M13.
		assert_float(absf(tent.x)).is_less(layout.lane_width + WorldPlan.WOOD_TO)
		assert_float(absf(tent.z)).is_greater(layout.separation_for_pass(0) * 0.5)
		assert_float(absf(tent.z)).is_less(half)


func test_the_wood_is_kept_out_of_the_pavilions() -> void:
	var layout: ArenaLayout = load("res://resources/tuning/arena_layout.tres")
	var half := layout.lane_length * 0.5
	for tent in DressingSpec.pavilions(half, layout.lane_width):
		assert_bool(DressingSpec.clear_of_pavilions(tent, half, layout.lane_width)) \
			.override_failure_message("a tree may stand in a tent").is_false()
		# And a metre outside the keep-out is clear again, or the rejection would
		# be eating the whole wood.
		var beyond := tent + Vector3(DressingSpec.PAVILION_CLEAR + 1.0, 0.0, 0.0)
		assert_bool(DressingSpec.clear_of_pavilions(beyond, half, layout.lane_width)) \
			.is_true()


## Every hour in every weather (M18): its sky and air under the sky's ceiling - except the sky
## itself at dawn and dusk, which may glow past it (decided at planning). The ground, the props and
## the winter palette are the landscapes' and are held above; the lanes keep their floor whatever
## the hour, because they are the same colours.
func test_every_hour_and_weather_stays_under_the_sky_ceiling() -> void:
	for time: StringName in WorldPick.TIMES:
		for weather: StringName in WorldPick.WEATHERS:
			for intensity: float in WorldPick.INTENSITIES:
				var atm := Atmosphere.at(WorldPick.HOURS[time], weather, intensity)
				var colours := atm.colours()
				for name: String in colours:
					var low_sun := (time == &"dawn" or time == &"dusk") \
						and (name == "top" or name == "horizon" or name == "haze")
					if low_sun:
						continue
					var colour := colours[name] as Color
					assert_float(colour.s).override_failure_message(
						"%s at %s (%.2f): %s carries %.2f of saturation"
						% [weather, time, intensity, name, colour.s]) \
						.is_less_equal(DressingSpec.SKY_CEILING)


## The lane under snow and the torch's iron are scenery like the rest.
func test_the_winter_track_and_the_torch_are_desaturated() -> void:
	assert_float(Vista.TRODDEN.s).is_less_equal(DressingSpec.SCENERY_CEILING)
	assert_float(DressingSpec.IRON.s).is_less_equal(DressingSpec.SCENERY_CEILING)
