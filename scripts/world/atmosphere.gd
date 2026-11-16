extends RefCounted
class_name Atmosphere
## The light and the air at an hour, in a weather (M18): where the sun or the moon is, what colour
## everything is lit and filled with, the sky, the fog, and how wet, white, windy and lit the
## world is.
##
## [b]Numbers, and no rendering[/b] (docs/DESIGN.md, "The architecture"), like everything under
## [code]scripts/world/[/code]. [Daylight] draws one of these and [Weather] reads the rest, so the
## palette test, the endless mode and a headless check can all ask what an hour looks like
## without a window.
##
## [b]A continuous clock.[/b] Time is an hour from 0 to 24 (the endless seam). The four times a
## match rolls are stops on it ([constant WorldPick.HOURS]), and between them the clock passes
## through first and last light and two twilights, so a day that rolls on goes dusk, last light,
## twilight, night, pre-dawn, first light, dawn - and the one light changes from sun to moon only
## between last light and twilight (and back between pre-dawn and first light), while it is too
## dim to be seen moving. tests/sim/atmosphere_test.gd holds it to that.
##
## [b]The low sun sits across the lane[/b] (decided at v0.16.3). The lane runs along z, so dawn's
## sun is due +x and dusk's due -x: neither rider ever charges into it, and the long shadows fall
## across the lists. Noon keeps the sun M1 placed, and the moon stands across the lane too.
##
## [b]The weather is laid over the hour.[/b] Rain, storm and snow cloud the sky, dull and cool the
## light, and thicken the fog - a little, and capped (decided at Start M18), because the 500 m read
## is judged in that fog and [code]tools/weather_check.sh[/code] holds every combination to it.

## The gameplay fog (Daylight's since M17, M1's density), and how far weather may thicken it.
const FOG_BASE := 0.0012
const FOG_CAP := 0.0018
## How much of rain's and snow's thickening of the fog stays by day (v0.21.0, decided at M21: "lift
## heavy noon weather"). Measured over the Long Road's 88 worlds, heavy rain and snow at noon left a
## rider at 500 m 67-69% of its clear-noon read, under the 70% floor; at night the banners' glow
## carries it, so the night keeps all of it.
const DAY_RAIN_FOG := 0.4
const DAY_SNOW_FOG := 0.6

## Noon's sky, which is M13's sky kept: a little more colour than the ground, and still under
## [constant DressingSpec.SKY_CEILING]. Held there by tests/client/dressing_palette_test.gd.
const NOON_TOP := Color(0.36, 0.47, 0.64)
const NOON_HORIZON := Color(0.72, 0.74, 0.70)
## Below the horizon: the haze, a shade darker. Any ray that escapes the land meets this.
const NOON_BELOW := Color(0.66, 0.68, 0.66)
## The light the shade is filled with, from the sky rather than from the sun.
const NOON_AMBIENT := Color(0.64, 0.68, 0.74)
const NOON_AMBIENT_ENERGY := 0.55
## How far the mountains' haze leans from the horizon toward the sky's blue.
const HAZE_BLUE := 0.22

## One stop on the clear-sky clock. Every field interpolates.
class Stop extends RefCounted:
	var hour := 12.0
	## The light's rotation in degrees (pitch down, yaw), as [DirectionalLight3D.rotation] takes it.
	var pitch := -48.0
	var yaw := 38.0
	var light := Color(1.0, 0.97, 0.92)
	var energy := 1.1
	## 0 for the sun, 1 for the moon: which body the one light is.
	var moon := 0.0
	var ambient := Color(0.64, 0.68, 0.74)
	var ambient_energy := 0.55
	var top := Color(0.36, 0.47, 0.64)
	var horizon := Color(0.72, 0.74, 0.70)
	var below := Color(0.66, 0.68, 0.66)
	var stars := 0.0
	## The lane colours' glow on banners and pennants, 0 to 1.
	var glow := 0.0
	## Whether the torches burn, 0 to 1.
	var torches := 0.0

	func _init(p_hour := 12.0) -> void:
		hour = p_hour


var hour := 12.0
var weather: StringName = &"clear"
var intensity := WorldPick.INTENSITY_DEFAULT

## The one light: its rotation, colour and energy, and whether it is the moon.
var pitch := -48.0
var yaw := 38.0
var light := Color(1.0, 0.97, 0.92)
var energy := 1.1
var moon := 0.0
var ambient := Color(0.64, 0.68, 0.74)
var ambient_energy := 0.55
## The sky.
var top := Color(0.36, 0.47, 0.64)
var horizon := Color(0.72, 0.74, 0.70)
var below := Color(0.66, 0.68, 0.66)
var sun_disc := 1.0
var moon_disc := 0.0
var stars := 0.0
var cloud_cover := 0.38
var cloud_colour := Color(0.93, 0.93, 0.92)
var cloud_shade := Color(0.64, 0.67, 0.71)
## The air.
var fog_density := FOG_BASE
## The world.
var wind := 0.2
var wet := 0.0
var snow := 0.0
## How hard it is falling, 0 to 1, and what: rain or snow.
var precipitation := 0.0
var snowing := false
var glow := 0.0
var torches := 0.0
## Whether lightning strikes.
var lightning := false


## The clear-sky clock, in hour order. Noon is M13's sky and M1's sun, kept exactly, so a match at
## noon in clear weather looks as it did at M17.
static func stops() -> Array[Stop]:
	var out: Array[Stop] = []

	var predawn := Stop.new(4.5)
	predawn.pitch = -24.0
	predawn.yaw = 30.0
	predawn.light = Color(0.62, 0.68, 0.88)
	predawn.energy = 0.10
	predawn.moon = 1.0
	predawn.ambient = Color(0.34, 0.37, 0.48)
	predawn.ambient_energy = 0.42
	predawn.top = Color(0.13, 0.15, 0.22)
	predawn.horizon = Color(0.40, 0.38, 0.44)
	predawn.below = Color(0.20, 0.21, 0.25)
	predawn.stars = 0.35
	predawn.glow = 0.8
	predawn.torches = 1.0
	out.append(predawn)

	# First light: the moon has gone and the sun is not up. The one light changes body here, while
	# it is too dim to see it move.
	var first := Stop.new(5.3)
	first.pitch = -2.0
	first.yaw = 90.0
	first.light = Color(0.95, 0.68, 0.54)
	first.energy = 0.16
	first.ambient = Color(0.45, 0.46, 0.54)
	first.ambient_energy = 0.44
	first.top = Color(0.22, 0.26, 0.36)
	first.horizon = Color(0.62, 0.50, 0.50)
	first.below = Color(0.36, 0.34, 0.36)
	first.stars = 0.1
	first.glow = 0.6
	first.torches = 1.0
	out.append(first)

	# Dawn: a low gold sun due +x, a pink-gold horizon (allowed past the sky's ceiling, at dawn and
	# dusk only), and the torches still lit from the night.
	var dawn := Stop.new(WorldPick.HOURS[&"dawn"])
	dawn.pitch = -7.0
	dawn.yaw = 90.0
	dawn.light = Color(1.0, 0.76, 0.56)
	dawn.energy = 0.85
	dawn.ambient = Color(0.62, 0.60, 0.66)
	dawn.ambient_energy = 0.50
	dawn.top = Color(0.42, 0.49, 0.66)
	dawn.horizon = Color(0.97, 0.74, 0.60)
	dawn.below = Color(0.70, 0.64, 0.62)
	dawn.glow = 0.3
	dawn.torches = 1.0
	out.append(dawn)

	var noon := Stop.new(WorldPick.HOURS[&"noon"])
	noon.light = Color(1.0, 1.0, 1.0)
	noon.energy = 1.1
	noon.ambient = NOON_AMBIENT
	noon.ambient_energy = NOON_AMBIENT_ENERGY
	noon.top = NOON_TOP
	noon.horizon = NOON_HORIZON
	noon.below = NOON_BELOW
	out.append(noon)

	# Dusk: lower and redder than dawn, due -x.
	var dusk := Stop.new(WorldPick.HOURS[&"dusk"])
	dusk.pitch = -6.0
	dusk.yaw = -90.0
	dusk.light = Color(1.0, 0.66, 0.42)
	dusk.energy = 0.80
	dusk.ambient = Color(0.62, 0.55, 0.58)
	dusk.ambient_energy = 0.48
	dusk.top = Color(0.33, 0.37, 0.56)
	dusk.horizon = Color(0.98, 0.60, 0.38)
	dusk.below = Color(0.64, 0.53, 0.49)
	dusk.glow = 0.45
	dusk.torches = 1.0
	out.append(dusk)

	# Last light: the sun is down and the moon not yet the light. See first light.
	var last := Stop.new(19.7)
	last.pitch = -2.0
	last.yaw = -90.0
	last.light = Color(0.95, 0.58, 0.42)
	last.energy = 0.16
	last.ambient = Color(0.44, 0.42, 0.50)
	last.ambient_energy = 0.43
	last.top = Color(0.20, 0.22, 0.34)
	last.horizon = Color(0.62, 0.44, 0.40)
	last.below = Color(0.34, 0.30, 0.31)
	last.stars = 0.1
	last.glow = 0.7
	last.torches = 1.0
	out.append(last)

	var twilight := Stop.new(20.5)
	twilight.pitch = -22.0
	twilight.yaw = -80.0
	twilight.light = Color(0.62, 0.68, 0.88)
	twilight.energy = 0.10
	twilight.moon = 1.0
	twilight.ambient = Color(0.34, 0.36, 0.48)
	twilight.ambient_energy = 0.42
	twilight.top = Color(0.14, 0.16, 0.24)
	twilight.horizon = Color(0.42, 0.37, 0.42)
	twilight.below = Color(0.21, 0.21, 0.25)
	twilight.stars = 0.35
	twilight.glow = 0.8
	twilight.torches = 1.0
	out.append(twilight)

	# Night: bright and moonlit (decided at planning). Silver-blue moonlight across the lane, stars,
	# the banners glowing in their lane colours and the torches lit along both rails.
	var night := Stop.new(WorldPick.HOURS[&"night"])
	night.pitch = -40.0
	night.yaw = -68.0
	night.light = Color(0.66, 0.74, 0.95)
	night.energy = 0.42
	night.moon = 1.0
	night.ambient = Color(0.36, 0.42, 0.58)
	night.ambient_energy = 0.50
	night.top = Color(0.08, 0.10, 0.14)
	night.horizon = Color(0.19, 0.22, 0.28)
	night.below = Color(0.12, 0.14, 0.17)
	night.stars = 0.85
	night.glow = 1.0
	night.torches = 1.0
	out.append(night)
	return out


## The atmosphere of [param pick]: its hour, in its weather.
static func of(pick: WorldPick) -> Atmosphere:
	var p := pick if pick != null else WorldPick.default_pick()
	var out := at(p.hour, p.weather, p.intensity)
	# Snow lies all winter on the Long Road (decided at Start M21), whatever falls: the ground is
	# white under a clear sky too. Only the ground: the sky is the weather's.
	if p.snow_lies():
		out.snow = 1.0
	return out


## The atmosphere at [param p_hour] (0 to 24) in [param p_weather], falling at [param p_intensity].
static func at(p_hour: float, p_weather: StringName = &"clear",
		p_intensity: float = WorldPick.INTENSITY_DEFAULT) -> Atmosphere:
	var out := Atmosphere.new()
	out.hour = fposmod(p_hour, 24.0) if is_finite(p_hour) else 12.0
	out.weather = p_weather if WorldPick.WEATHERS.has(p_weather) else &"clear"
	out.intensity = clampf(p_intensity, 0.0, 1.0)
	out._clock()
	out._overcast()
	return out


## Where on the clock [member hour] falls: the two stops either side, and how far between.
func _clock() -> void:
	var list := stops()
	var after := 0
	while after < list.size() and list[after].hour <= hour:
		after += 1
	var a: Stop = list[(after - 1 + list.size()) % list.size()]
	var b: Stop = list[after % list.size()]
	var span := fposmod(b.hour - a.hour, 24.0)
	var into := fposmod(hour - a.hour, 24.0)
	var t := 0.0 if span <= 0.0001 else clampf(into / span, 0.0, 1.0)
	# Eased, so a stop is a place the clock lingers rather than a corner it turns.
	t = smoothstep(0.0, 1.0, t)
	pitch = lerpf(a.pitch, b.pitch, t)
	yaw = rad_to_deg(lerp_angle(deg_to_rad(a.yaw), deg_to_rad(b.yaw), t))
	light = a.light.lerp(b.light, t)
	energy = lerpf(a.energy, b.energy, t)
	moon = lerpf(a.moon, b.moon, t)
	ambient = a.ambient.lerp(b.ambient, t)
	ambient_energy = lerpf(a.ambient_energy, b.ambient_energy, t)
	top = a.top.lerp(b.top, t)
	horizon = a.horizon.lerp(b.horizon, t)
	below = a.below.lerp(b.below, t)
	stars = lerpf(a.stars, b.stars, t)
	glow = lerpf(a.glow, b.glow, t)
	torches = lerpf(a.torches, b.torches, t)
	sun_disc = 1.0 - moon
	moon_disc = moon
	# The clouds are lit by the hour: white at noon, tinted by a low sun's horizon, and grey-blue
	# by the moon. Exactly M17's at a clear noon, where the light is at its fullest.
	var bright := smoothstep(0.08, 1.1, energy)
	var tint := 0.5 * (1.0 - smoothstep(0.75, 1.1, energy))
	cloud_colour = _times(Color(0.93, 0.93, 0.92).lerp(horizon, tint), lerpf(0.24, 1.0, bright))
	cloud_shade = _times(Color(0.64, 0.67, 0.71).lerp(top, tint), lerpf(0.22, 1.0, bright))


## Lay the weather over the clear sky: cloud, a duller and cooler light, a thicker fog, wind, and
## what falls.
func _overcast() -> void:
	# How far the sky is drawn toward a flat grey, by weather and by how hard it falls.
	var gloom := 0.0
	match weather:
		&"rain":
			gloom = 0.55 + 0.25 * intensity
			cloud_cover = 0.78 + 0.14 * intensity
			wind = 0.40 + 0.15 * intensity
			wet = 1.0
			precipitation = intensity
			fog_density = FOG_BASE * (1.0 + 0.25 * intensity * lerpf(DAY_RAIN_FOG, 1.0, moon))
		&"storm":
			gloom = 0.82 + 0.12 * intensity
			cloud_cover = 0.97
			wind = 0.85 + 0.15 * intensity
			wet = 1.0
			precipitation = 0.55 + 0.45 * intensity
			fog_density = FOG_BASE * (1.0 + 0.40 * intensity)
			lightning = true
			torches = 1.0
			glow = maxf(glow, 0.35)
		&"snow":
			gloom = 0.50 + 0.25 * intensity
			cloud_cover = 0.82 + 0.12 * intensity
			wind = 0.30 + 0.15 * intensity
			snow = 1.0
			precipitation = intensity
			snowing = true
			fog_density = FOG_BASE * (1.0 + 0.50 * intensity * lerpf(DAY_SNOW_FOG, 1.0, moon))
		_:
			wind = 0.2
	fog_density = minf(fog_density, FOG_CAP)
	if gloom <= 0.0:
		return
	# The overcast is a grey at the horizon's own brightness, a little darker overhead: the colour of
	# the hour survives in its value, and loses most of its hue.
	var grey_h := Color(horizon.get_luminance(), horizon.get_luminance(), horizon.get_luminance())
	var cool := Color(0.97, 0.99, 1.03)
	horizon = horizon.lerp(grey_h * cool, gloom * 0.85)
	var grey_t := _times(Color(top.get_luminance(), top.get_luminance(), top.get_luminance()), 0.92)
	top = top.lerp(grey_t * cool, gloom * 0.9)
	below = below.lerp(Color(below.get_luminance(), below.get_luminance(), below.get_luminance()), gloom)
	# A storm darkens the day; snow brightens the shade, because the ground throws the light back.
	var dim := 1.0 - 0.42 * gloom
	if weather == &"storm":
		dim = 1.0 - 0.6 * gloom
		horizon = _times(horizon, 0.80)
		top = _times(top, 0.72)
	energy *= dim
	var flat := Color(light.get_luminance(), light.get_luminance(), light.get_luminance())
	light = light.lerp(flat, gloom * 0.6)
	ambient = ambient.lerp(Color(ambient.get_luminance(), ambient.get_luminance(),
		ambient.get_luminance()), gloom * 0.5)
	ambient_energy *= 1.0 + (0.45 if weather == &"snow" else 0.15) * gloom
	sun_disc *= 1.0 - gloom
	moon_disc *= 1.0 - 0.9 * gloom
	stars *= 1.0 - gloom
	cloud_colour = cloud_colour.lerp(horizon.lightened(0.08), gloom * 0.7)
	cloud_shade = cloud_shade.lerp(horizon.darkened(0.25), gloom * 0.8)


## [param c] scaled by [param k], its alpha left alone ([code]Color * float[/code] scales that too).
static func _times(c: Color, k: float) -> Color:
	return Color(c.r * k, c.g * k, c.b * k, c.a)


## The colour the mountains' haze fades to: the horizon, leaning a little toward the sky.
func haze() -> Color:
	return horizon.lerp(top, HAZE_BLUE)


## The time of day nearest [member hour], as [WorldPick] names it.
func time_key() -> StringName:
	var p := WorldPick.new()
	p.hour = hour
	return p.time_key()


## The atmosphere [param t] of the way from [param a] to [param b] (the endless seam's smooth
## transitions): a storm rolling in between stages, or a day rolling on.
##
## Every number and colour is averaged; whether lightning strikes and what falls follow whichever
## side of halfway the blend is, as [method LandscapeParams.blend] treats what cannot be averaged.
static func blend(a: Atmosphere, b: Atmosphere, t: float) -> Atmosphere:
	t = clampf(t, 0.0, 1.0)
	var near := a if t < 0.5 else b
	var out := Atmosphere.new()
	out.hour = fposmod(a.hour + _hour_gap(a.hour, b.hour) * t, 24.0)
	out.weather = near.weather
	out.intensity = lerpf(a.intensity, b.intensity, t)
	out.pitch = lerpf(a.pitch, b.pitch, t)
	out.yaw = rad_to_deg(lerp_angle(deg_to_rad(a.yaw), deg_to_rad(b.yaw), t))
	out.light = a.light.lerp(b.light, t)
	out.energy = lerpf(a.energy, b.energy, t)
	out.moon = lerpf(a.moon, b.moon, t)
	out.ambient = a.ambient.lerp(b.ambient, t)
	out.ambient_energy = lerpf(a.ambient_energy, b.ambient_energy, t)
	out.top = a.top.lerp(b.top, t)
	out.horizon = a.horizon.lerp(b.horizon, t)
	out.below = a.below.lerp(b.below, t)
	out.sun_disc = lerpf(a.sun_disc, b.sun_disc, t)
	out.moon_disc = lerpf(a.moon_disc, b.moon_disc, t)
	out.stars = lerpf(a.stars, b.stars, t)
	out.cloud_cover = lerpf(a.cloud_cover, b.cloud_cover, t)
	out.cloud_colour = a.cloud_colour.lerp(b.cloud_colour, t)
	out.cloud_shade = a.cloud_shade.lerp(b.cloud_shade, t)
	out.fog_density = lerpf(a.fog_density, b.fog_density, t)
	out.wind = lerpf(a.wind, b.wind, t)
	out.wet = lerpf(a.wet, b.wet, t)
	out.snow = lerpf(a.snow, b.snow, t)
	out.precipitation = lerpf(a.precipitation if a.snowing == near.snowing else 0.0,
		b.precipitation if b.snowing == near.snowing else 0.0, t)
	out.snowing = near.snowing
	out.glow = lerpf(a.glow, b.glow, t)
	out.torches = lerpf(a.torches, b.torches, t)
	out.lightning = near.lightning
	return out


## The short way round the clock from [param from] to [param to], in hours: a day rolling on from
## 23:00 to 01:00 goes forward two hours, not back twenty-two.
static func _hour_gap(from: float, to: float) -> float:
	return fposmod(to - from + 12.0, 24.0) - 12.0


## Where the light comes from: the direction the sun or moon is in, seen from the ground.
func toward_light() -> Vector3:
	var basis := Basis.from_euler(Vector3(deg_to_rad(pitch), deg_to_rad(yaw), 0.0))
	return basis.z.normalized()


## Every colour this atmosphere draws the sky and the air in, for the palette test.
func colours() -> Dictionary:
	return {"top": top, "horizon": horizon, "below": below, "ambient": ambient, "haze": haze(),
		"cloud": cloud_colour, "cloud_shade": cloud_shade}


func describe() -> String:
	return "%05.2fh %s · light %.2f%s · fog %.5f · cloud %.2f · wind %.2f · fall %.2f%s%s" % [
		hour, weather, energy, " (moon)" if moon > 0.5 else "", fog_density, cloud_cover, wind,
		precipitation, " · torches" if torches > 0.5 else "", " · lightning" if lightning else ""]
