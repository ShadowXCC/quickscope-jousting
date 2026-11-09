extends RefCounted
class_name Loadout
## What one chair is painted with: a horse camo and a rifle camo, by id.
##
## [b]Two ids and nothing else, because the camos are baked into the build.[/b]
## The whole cosmetic layer crosses the wire as this: the host collects a
## loadout from each peer as it seats it and republishes the table to everybody,
## on the same cadence as the seat mapping and the rules. Nothing here reaches
## [code]sim/[/code] - a camo is never a hitbox, and the rewind has never heard
## of it - so a loadout arriving late, early or not at all cannot change who
## got shot.
##
## [b]One per local player, not one per machine.[/b] M6 made two people on one
## sofa genuinely separate (see [SeatTable]), and a shared paint job would undo
## that for the one thing in the game that is purely theirs. So the save file
## holds a profile per slot and both are sent.

## The id meaning "no paint": the greybox material the game had before M8.
## Reachable from the armory, and what an id nobody recognises is never
## resolved to - see [method CamoLibrary.resolve].
const BARE := &"bare"

var horse: StringName = &""
var rifle: StringName = &""


static func make(horse_id: StringName, rifle_id: StringName) -> Loadout:
	var out := Loadout.new()
	out.horse = horse_id
	out.rifle = rifle_id
	return out


## The loadout a player who has never opened the armory is wearing.
static func starter() -> Loadout:
	return Loadout.make(
		CamoLibrary.default_for(CamoDefinition.Slot.HORSE),
		CamoLibrary.default_for(CamoDefinition.Slot.RIFLE))


## This loadout with both ids checked against the library.
##
## Called on everything that arrives from outside the process: the save file,
## and a peer's published choice. See [method CamoLibrary.resolve].
func resolved() -> Loadout:
	return Loadout.make(
		CamoLibrary.resolve(horse, CamoDefinition.Slot.HORSE),
		CamoLibrary.resolve(rifle, CamoDefinition.Slot.RIFLE))


func camo_for(slot: CamoDefinition.Slot) -> CamoDefinition:
	return CamoLibrary.by_id(horse if slot == CamoDefinition.Slot.HORSE else rifle)


func id_for(slot: CamoDefinition.Slot) -> StringName:
	return horse if slot == CamoDefinition.Slot.HORSE else rifle


func with(slot: CamoDefinition.Slot, id: StringName) -> Loadout:
	if slot == CamoDefinition.Slot.HORSE:
		return Loadout.make(id, rifle)
	return Loadout.make(horse, id)


func equals(other: Loadout) -> bool:
	return other != null and other.horse == horse and other.rifle == rifle


## Strings rather than StringNames: this goes through JSON and through the
## multiplayer API, and neither keeps the distinction.
func to_dict() -> Dictionary:
	return {"horse": String(horse), "rifle": String(rifle)}


## [b]Only an actual string is read, and that is not belt-and-braces.[/b] This
## parses a dictionary that arrived over the wire or out of a save file, and
## [code]String(value)[/code] has no constructor for an [Array] or a
## [Dictionary] - it raises, which on the receiving end of an RPC means a peer
## can stop another peer by sending [code]{"horse": []}[/code]. Anything that is
## not a string is therefore read as the empty id, which [method resolved] turns
## into the default camo.
static func from_dict(data: Dictionary) -> Loadout:
	return Loadout.make(_id_in(data, "horse"), _id_in(data, "rifle"))


static func _id_in(data: Dictionary, key: String) -> StringName:
	var value: Variant = data.get(key, "")
	if value is String or value is StringName:
		return StringName(value)
	return &""


func describe() -> String:
	return "%s / %s" % [horse, rifle]
