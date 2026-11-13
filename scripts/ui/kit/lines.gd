extends RefCounted
class_name Lines
## Every word the menus say, out of resources/ui/lines.json (M14, docs/UI_FLOW.md §1), so the
## jokes can be pruned without touching code. Code only knows the keys.
##
## [b]A missing key reads as the key itself[/b], never as an empty string: a pruned line shows
## up as "duel" on a button, which is a thing somebody notices, rather than as a blank button,
## which is a thing a check passes.

const PATH := "res://resources/ui/lines.json"

static var _data := {}
## Per list, the order lines are dealt in, so a splash does not repeat until the deck is out.
static var _decks := {}


static func data() -> Dictionary:
	if _data.is_empty():
		var text := FileAccess.get_file_as_string(PATH)
		var parsed: Variant = JSON.parse_string(text) if text != "" else null
		_data = parsed if parsed is Dictionary else {"_": "unreadable"}
		if not (parsed is Dictionary):
			push_warning("[ui] %s would not parse; the menus will show their keys" % PATH)
	return _data


## The [flavour name, plain subtitle] for `id`.
static func label(id: String) -> PackedStringArray:
	var entry: Variant = (data().get("labels", {}) as Dictionary).get(id)
	if entry is Array and (entry as Array).size() >= 2:
		return PackedStringArray([String(entry[0]), String(entry[1])])
	return PackedStringArray([id.to_upper(), ""])


static func title(id: String) -> String:
	return String((data().get("titles", {}) as Dictionary).get(id, id.capitalize()))


static func discord(id: String) -> String:
	return String((data().get("discord", {}) as Dictionary).get(id, ""))


## A line from `section`.`key`, or `fallback`.
static func line(section: String, key: String, fallback := "") -> String:
	var block: Variant = data().get(section, {})
	if block is Dictionary:
		var value: Variant = (block as Dictionary).get(key)
		if value is String:
			return value
	return fallback if fallback != "" else key


## The list at `path` ("splash", "locked.ranked").
static func list(path: String) -> PackedStringArray:
	var node: Variant = data()
	for part in path.split("."):
		node = (node as Dictionary).get(part) if node is Dictionary else null
	var out := PackedStringArray()
	if node is Array:
		for entry: Variant in node:
			out.append(String(entry))
	return out


## The next line from the list at `path`, dealt from a shuffled deck so none repeats until all
## have been seen. Empty if the list is.
static func deal(path: String, rng: RandomNumberGenerator = null) -> String:
	var all := list(path)
	if all.is_empty():
		return ""
	var deck: Array = _decks.get(path, [])
	if deck.is_empty():
		deck = range(all.size())
		var r := rng if rng != null else RandomNumberGenerator.new()
		for i in range(deck.size() - 1, 0, -1):
			var j := r.randi_range(0, i)
			var t: Variant = deck[i]
			deck[i] = deck[j]
			deck[j] = t
	var index := int(deck.pop_back())
	_decks[path] = deck
	return all[clampi(index, 0, all.size() - 1)]


static func forget() -> void:
	_data.clear()
	_decks.clear()
