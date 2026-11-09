extends RefCounted
class_name CamoPaint
## Turns a [CamoDefinition] into the material that draws it.
##
## [b]Built here, assigned by the views.[/b] [MountView] and [RiderView] are
## still the only two places in the game that put a material on a mesh - the
## rule their own comments state - and this does not break that: it hands a
## material back and touches nothing. The armory's preview is the third caller,
## and it is a menu rather than a view of the simulation.
##
## [b]One material per camo and base colour, shared by every mesh wearing it.[/b]
## A 2v2 is four riders on two horses and, with a splitscreen pair, two cameras;
## a material built per mesh would be eight nearly identical shader instances and
## eight uniform uploads for what is one pipeline. They are immutable once built,
## so sharing them is safe, and the cache is keyed on both the camo and the base
## colour because the unpainted fallback differs between the horse and the rifle.
##
## [b]Nothing here is in [code]sim/[/code] and nothing here is networked.[/b] A
## camo is never a hitbox. See [Loadout] for what actually crosses the wire.

const SHADER := preload("res://shaders/camo.gdshader")

static var _cache := {}


## The material for [param camo], or null if there is no camo to paint - in which
## case the caller uses whatever flat material it would have used before M8.
##
## [param base] is what shows through where the surface takes no paint. On the
## greybox nothing does, so it only matters for the preview's fade; it is passed
## anyway because M11's mask channel will make it visible on every model.
static func material_for(camo: CamoDefinition, base: Color) -> ShaderMaterial:
	if camo == null:
		return null
	var key := "%s|%s" % [camo.id, base.to_html(false)]
	if _cache.has(key):
		return _cache[key]
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter(&"pattern", camo.pattern)
	# A plain Array of Colors rather than the PackedColorArray: a vec4[] uniform
	# is set from an Array, and going through the packed type depends on a
	# conversion that is not part of the documented contract.
	var colours: Array = []
	for colour: Color in camo.padded_palette():
		colours.append(colour)
	material.set_shader_parameter(&"palette", colours)
	material.set_shader_parameter(&"bands", camo.band_count())
	material.set_shader_parameter(&"pattern_scale", camo.pattern_scale)
	material.set_shader_parameter(&"base_colour", base)
	material.set_shader_parameter(&"paint", 1.0)
	_cache[key] = material
	return material


## The material for the camo named [param id], if it fits [param slot].
##
## [b]Resolved, so an id this build does not have paints the default rather than
## nothing.[/b] Ids arrive from a save file and from other peers, and an unknown
## one has to be a cosmetic non-event. [constant Loadout.BARE] is the one id that
## deliberately returns null: it is how a player asks for the bare greybox.
static func for_id(id: StringName, slot: CamoDefinition.Slot, base: Color) -> ShaderMaterial:
	if id == Loadout.BARE:
		return null
	return material_for(CamoLibrary.by_id(CamoLibrary.resolve(id, slot)), base)


## How many distinct materials have been built. Read by the armory check, which
## is how "camos applied to horse and rifle" is asserted without a screenshot.
static func cached() -> int:
	return _cache.size()


static func clear_cache() -> void:
	_cache.clear()
