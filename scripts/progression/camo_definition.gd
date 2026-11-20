extends Resource
class_name CamoDefinition
## One paint scheme: a pattern, the colours it is remapped through, the slot it
## fits, and what owning it is supposed to cost.
##
## docs/DESIGN.md asks for exactly this - "pattern texture ref, 2-4 palette
## colours, target slot (horse / rifle), unlock criterion" - as a [Resource], so
## a new camo is a file in [code]resources/camos/[/code] and not a line of code.
##
## [b]The definitions are baked into the build, so only the [member id] travels.[/b]
## Every peer has every camo on disk before the match starts, which is what makes
## a loadout four bytes on the wire instead of a texture: the host republishes
## ids and each end looks up its own copy. See [Loadout] and [CamoLibrary].
##
## [b]The pattern is a mask, not a picture.[/b] One channel, sampled triplanar in
## object space by [code]shaders/camo.gdshader[/code], and its value picks a
## palette entry. That is why the patterns here are procedural noise rather than
## authored images: the greybox primitives have no UV layout worth sampling, and
## a triplanar mask needs none. M11 swaps in real models with a real mask channel
## and nothing in this file changes.

## Which part a camo is painted on. A horse camo cannot be put on a rifle: the
## pattern scales are an order of magnitude apart, and a 2.7 m blotch on a 1.5 m
## barrel is one colour.
enum Slot {HORSE, RIFLE}

## Stable key. What the save file holds and what crosses the wire, so renaming
## one of these invalidates a player's loadout - change [member display_name]
## instead.
@export var id: StringName = &""

## What the armory calls it.
@export var display_name: String = ""

@export var slot: Slot = Slot.HORSE

## The mask. One channel is read ([code]r[/code]); anything tiling works, and
## everything shipped is a seamless [NoiseTexture2D] generated at load.
@export var pattern: Texture2D = null

## Two to four colours, in the order the mask bands through them - darkest
## first, by convention, so the band index reads as depth.
##
## [b]Kept to a narrow value range on purpose.[/b] The whole art direction is
## that a rider reads at 500 m (docs/DESIGN.md), and a high-contrast camo on the
## horse is a silhouette-breaking device - which is realistic and exactly wrong
## here. Palettes that span more than about 0.35 in luminance are rejected by
## [method validate].
@export var palette: PackedColorArray = PackedColorArray()

## How many times the mask tiles per metre of object space. Larger is finer.
@export var pattern_scale: float = 0.6

## Which stat has to reach [member unlock_at] before this is owned, or empty for
## something everybody starts with.
##
## Written at M8 and enforced from M16, when [member UnlockRules.all_unlocked] went
## off (decided at Start M16).
@export var unlock_stat: StringName = &""
@export var unlock_at: int = 0
## Which column of the record the stat is counted in: [code]people[/code] (every camo
## shipped at M16) or [code]practice[/code], for camos added later (settled at Start M16).
@export var unlock_bucket: StringName = &"people"

## The grade a tourney camo is won for (M20, decided at Start M20: a horse and a rifle for winning
## each grade, at any size), or empty for a camo earned by a stat. A tourney camo counts in the
## practice column, as the tourney does, and Champion knights wear them.
@export var unlock_tourney: StringName = &""

## The grade a Long Road camo is won for (M22, decided at Start M22: a horse and a rifle for each grade
## ridden to the capital), or empty. Practice column, as the road is; no knight wears one.
@export var unlock_road: StringName = &""

## Won in a GRAND TOURNEY (M27, settled at Start M27: Laurel and Laurelled for a first win), or not.
## Counted on the Grand Tourney's own record; no knight wears one.
@export var unlock_grand := false


## How many palette entries the shader should band through, clamped to what it
## supports.
func band_count() -> int:
	return clampi(palette.size(), 2, 4)


## The palette as the shader wants it: always four entries, the last repeated to
## fill. A two-colour camo and a four-colour camo are then the same uniform
## upload and the same shader.
func padded_palette() -> PackedColorArray:
	var out := PackedColorArray()
	if palette.is_empty():
		for _i in range(4):
			out.append(Color.MAGENTA)
		return out
	for i in range(4):
		out.append(palette[mini(i, palette.size() - 1)])
	return out


## Whether this is an always-owned camo.
func is_starter() -> bool:
	return unlock_tourney == &"" and unlock_road == &"" and not unlock_grand \
		and (unlock_stat == &"" or unlock_at <= 0)


## Whether this is won in a Grand Tourney (M27).
func is_grand() -> bool:
	return unlock_grand


## Whether this is won on the Long Road (M22).
func is_road() -> bool:
	return unlock_road != &""


## Whether this is won in a tourney (M20).
func is_tourney() -> bool:
	return unlock_tourney != &""


## What is wrong with this definition, or an empty array. Checked by a unit test
## over every shipped camo rather than discovered by a player looking at
## magenta.
func validate() -> PackedStringArray:
	var faults := PackedStringArray()
	if id == &"":
		faults.append("no id")
	if display_name == "":
		faults.append("%s: no display name" % id)
	if pattern == null:
		faults.append("%s: no pattern" % id)
	if palette.size() < 2 or palette.size() > 4:
		faults.append("%s: %d palette colours, wanted 2 to 4" % [id, palette.size()])
	if pattern_scale <= 0.0:
		faults.append("%s: pattern scale %.2f is not positive" % [id, pattern_scale])
	if is_grand():
		pass
	elif is_tourney():
		if not TourneyConfig.GRADES.has(unlock_tourney):
			faults.append("%s: won in a %s, which is not a grade" % [id, unlock_tourney])
	elif is_road():
		if not RoadConfig.GRADES.has(unlock_road):
			faults.append("%s: won on %s, which is not a road's grade" % [id, unlock_road])
	elif not is_starter():
		if not StatSheet.KEYS.has(unlock_stat):
			faults.append("%s: unlocks on %s, which is not a counter" % [id, unlock_stat])
		if not StatSheet.BUCKETS.has(unlock_bucket):
			faults.append("%s: counts in %s, which is not a column" % [id, unlock_bucket])
	if palette.size() >= 2:
		var lo := 2.0
		var hi := -1.0
		for colour: Color in palette:
			lo = minf(lo, colour.get_luminance())
			hi = maxf(hi, colour.get_luminance())
		if hi - lo > 0.35:
			faults.append("%s: palette spans %.2f of luminance, wanted 0.35 or less" % [id, hi - lo])
	return faults
