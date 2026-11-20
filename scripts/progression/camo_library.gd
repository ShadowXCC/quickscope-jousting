extends RefCounted
class_name CamoLibrary
## Every camo in the build, by id.
##
## [b]An explicit list rather than a directory scan, and that is the point.[/b]
## The camos are baked into the game so that a loadout can travel as an id (see
## [Loadout]): if two peers could disagree about which camos exist, an id would
## not be enough. A [code]const[/code] list is the one form of that promise the
## export pipeline cannot quietly break - a scan of [code]res://[/code] depends
## on what the export filter happened to include, and silently returns fewer
## camos in a packaged build than in the editor.
##
## [b]Loaded one at a time, and that is not a micro-optimisation.[/b] Loading all
## of these eagerly cost M2's shot check its coverage floor. The views used to ask
## for the starter camo in [method Node._ready], which is inside
## [method MatchSim._spawn_mounts], which runs before the session connects -
## so eight resource loads landed on the match-startup path, the handshake shifted
## by enough to move both riders, and a sweep that had been landing 13 to 15 hits
## in 17 started landing 11. Nothing about it looked like a cosmetic change.
##
## So: [method default_for] answers from [constant STARTERS] without loading
## anything, [method by_id] loads the one file it was asked for, and only
## [method for_slot] - the armory's list, in a menu, where a frame costs nothing -
## pulls them all in.
##
## Adding a camo is one line in [constant PATHS] and one file in
## [code]resources/camos/[/code]; a new starter is also one line in
## [constant STARTERS], and a unit test checks the two agree.

const PATHS := [
	"res://resources/camos/horse_hide.tres",
	"res://resources/camos/horse_woodland.tres",
	"res://resources/camos/horse_ash.tres",
	"res://resources/camos/horse_oxide.tres",
	"res://resources/camos/rifle_gunmetal.tres",
	"res://resources/camos/rifle_walnut.tres",
	"res://resources/camos/rifle_tundra.tres",
	"res://resources/camos/rifle_brass.tres",
	# The tourney's (M20): a horse and a rifle for each grade won, weakest first.
	"res://resources/camos/horse_homespun.tres",
	"res://resources/camos/rifle_hearthwood.tres",
	"res://resources/camos/horse_heraldic.tres",
	"res://resources/camos/rifle_pewter.tres",
	"res://resources/camos/horse_damask.tres",
	"res://resources/camos/rifle_silvered.tres",
	"res://resources/camos/horse_gilt.tres",
	"res://resources/camos/rifle_crowned.tres",
	# The Long Road's (M22): a horse and a rifle for each grade ridden to the capital, gentlest first.
	"res://resources/camos/horse_sackcloth.tres",
	"res://resources/camos/rifle_pilgrims_staff.tres",
	"res://resources/camos/horse_drovers_roan.tres",
	"res://resources/camos/rifle_ox_horn.tres",
	"res://resources/camos/horse_road_banner.tres",
	"res://resources/camos/rifle_waystone.tres",
	"res://resources/camos/horse_kingsroad.tres",
	"res://resources/camos/rifle_regalia.tres",
	# The Grand Tourney's (M27, settled at Start M27): a horse and a rifle for a first win.
	"res://resources/camos/horse_laurel.tres",
	"res://resources/camos/rifle_laurelled.tres",
]

## What each slot wears when nobody has chosen.
##
## [b]Named here rather than discovered by loading, which is the whole point.[/b]
## "The first camo declared for this slot" cannot be answered without reading
## every definition, and that is exactly the cost this class exists to avoid. A
## unit test asserts each of these names a camo that exists, fits the slot it is
## listed under, and is one nobody has to earn.
const STARTERS := {
	CamoDefinition.Slot.HORSE: &"horse_hide",
	CamoDefinition.Slot.RIFLE: &"rifle_gunmetal",
}

## Definitions loaded so far, by id. Immutable data, so one copy serves the
## armory, the two views and the unlock rules.
static var _by_id := {}
## Whether every path has been loaded. Only [method for_slot] and [method all]
## need that to be true.
static var _complete := false


## Every camo, loading any that have not been read yet. For the armory and the
## tests; never on the match-startup path.
static func all() -> Array[CamoDefinition]:
	_load_everything()
	var out: Array[CamoDefinition] = []
	for path: String in PATHS:
		var camo: CamoDefinition = _by_id.get(_id_of(path), null)
		if camo != null:
			out.append(camo)
	return out


## Every camo that fits [param slot], in the order they are declared - which is
## the order the armory lists them, so the starter is first.
static func for_slot(slot: CamoDefinition.Slot) -> Array[CamoDefinition]:
	var out: Array[CamoDefinition] = []
	for camo in all():
		if camo.slot == slot:
			out.append(camo)
	return out


## One camo, loading just its own file if this is the first ask.
static func by_id(id: StringName) -> CamoDefinition:
	if _by_id.has(id):
		return _by_id[id]
	if id == &"" or id == Loadout.BARE:
		return null
	for path: String in PATHS:
		if _id_of(path) == id:
			return _load(path)
	return null


static func has(id: StringName) -> bool:
	return by_id(id) != null


## The camo a slot wears when nobody has chosen: the first declared for it.
##
## Never the empty id. docs/DESIGN.md's done-when for M8 is that camos are
## applied to the horse and the rifle, so the default state is painted - the
## bare greybox is still reachable, by choosing [constant Loadout.BARE], but it
## is a choice rather than what everybody sees.
static func default_for(slot: CamoDefinition.Slot) -> StringName:
	return starter_id(slot)


## The starter's id, with nothing loaded. See [constant STARTERS].
static func starter_id(slot: CamoDefinition.Slot) -> StringName:
	return STARTERS.get(slot, &"")


## [param id] if it names a camo that fits [param slot], otherwise the default.
##
## [b]Every id that came from outside this process goes through here.[/b] A save
## file edited by hand and a loadout sent by a peer are the same problem: an id
## nobody has. Falling back to the default makes an unknown camo a cosmetic
## non-event instead of a null dereference in [RiderView].
static func resolve(id: StringName, slot: CamoDefinition.Slot) -> StringName:
	if id == Loadout.BARE:
		return id
	# Costs one file read for a known id and nothing at all for the starter,
	# which is what most chairs are wearing.
	if id == starter_id(slot):
		return id
	var camo := by_id(id)
	if camo != null and camo.slot == slot:
		return id
	return default_for(slot)


## The id a path holds, taken from its file name.
##
## A convention, and a checked one: a unit test asserts every file's own
## [member CamoDefinition.id] matches its name. It is what lets [method by_id]
## find one camo without reading the other seven.
static func _id_of(path: String) -> StringName:
	return StringName(path.get_file().get_basename())


static func _load(path: String) -> CamoDefinition:
	var camo := load(path) as CamoDefinition
	if camo == null:
		# Named rather than skipped: a camo that failed to load is a slot in the
		# armory that silently is not there, and PATHS is the only place it could
		# have gone wrong.
		push_error("[camo] %s did not load as a CamoDefinition" % path)
		return null
	if camo.id != _id_of(path):
		push_error("[camo] %s holds the id %s; the two must match" % [path, camo.id])
		return null
	_by_id[camo.id] = camo
	return camo


static func _load_everything() -> void:
	if _complete:
		return
	for path: String in PATHS:
		if not _by_id.has(_id_of(path)):
			_load(path)
	_complete = true


## How many definitions have actually been read off disk so far.
##
## Exists to be asserted on: [code]tests/sim/camo_test.gd[/code] uses it to pin
## that answering "what is the starter" and "paint this one camo" do not drag the
## other seven in. That is not a performance nicety - doing so put eight resource
## loads on the match-startup path and cost M2's shot check its coverage floor.
static func loaded_count() -> int:
	return _by_id.size()


## Forget what has been read, so a test can start from a cold library.
static func forget() -> void:
	_by_id.clear()
	_complete = false
