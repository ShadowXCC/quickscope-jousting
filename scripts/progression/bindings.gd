extends RefCounted
class_name Bindings
## The controls a player has remapped (M16, docs/UI_FLOW.md §4.6): one key or mouse button and one
## pad input per riding or match action, over the bindings [code]project.godot[/code] ships.
##
## [b]Settled at Start M16:[/b]
## - **Riding and match actions only** ([constant ACTIONS]): riding, aiming, fire, scope, ready,
##   the killcam skip, ride again, pause, next chair. The menus' confirm, back and tabs stay fixed,
##   so nobody can lock themselves out of the menus and the prompt bar's glyphs stay true.
## - **One key and one pad input each**, which is exactly what the defaults are.
## - **A clash swaps:** binding W to Fire hands Fire's old key to whatever had W, and the page says
##   so. Nothing ends up unbound by accident; the one way to unbind is to swap with an action
##   that had nothing in that column, which the page names too.
##
## [b]Still one action map, now edited in place.[/b] M6's rule (docs/DESIGN.md) is that a device
## is a filter over [code]project.godot[/code]'s actions, never a second set of them, and that
## holds: [method apply] replaces each action's key or pad event in the [InputMap] and every
## [InputDevice] re-reads it ([member InputDevice.map_generation]). So both splitscreen players
## share one set of bindings, as they share every other setting (DESIGN.md: no per-player split
## yet); a pad binding is every pad's.
##
## [b]Only what differs from the defaults is saved[/b], so a binding the game changes in a later
## build reaches every player who never touched it.

enum Column { KEYS, PAD }

## The rebindable actions, in the order the Bindings page lists them.
const ACTIONS: Array[StringName] = [
	&"ride_sprint", &"ride_brake", &"ride_left", &"ride_right", &"ride_lean_in", &"ride_lean_out",
	&"aim_left", &"aim_right", &"aim_up", &"aim_down", &"fire", &"scope",
	&"match_ready", &"killcam_skip", &"ride_reset", &"pause_menu", &"seat_cycle", &"view_toggle",
]

## The mouse buttons a binding may take. The wheel is not one: it has no "held".
const MOUSE_BUTTONS := [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE,
	MOUSE_BUTTON_XBUTTON1, MOUSE_BUTTON_XBUTTON2]
## How far a stick or trigger has to move to be taken as a binding.
const AXIS_TAKE := 0.6

## What shipped, snapshotted off the InputMap before anything was applied: action -> [key, pad],
## each an InputEvent or null.
static var _defaults := {}

## action -> {Column: InputEvent or null}, for what differs from the defaults.
var overrides := {}


## The shipped binding of `action` in `column`.
static func default_of(action: StringName, column: Column) -> InputEvent:
	_snapshot()
	var pair: Array = _defaults.get(action, [null, null])
	return pair[column]


## Take the defaults off the InputMap, once, before any [method apply] changes it.
static func _snapshot() -> void:
	if not _defaults.is_empty():
		return
	for action in ACTIONS:
		var pair: Array = [null, null]
		if InputMap.has_action(action):
			for event: InputEvent in InputMap.action_get_events(action):
				var column := column_of(event)
				if column >= 0 and pair[column] == null:
					pair[column] = event.duplicate()
		_defaults[action] = pair


## Which column `event` belongs in, or -1 for one that belongs in neither.
static func column_of(event: InputEvent) -> int:
	if event is InputEventKey or event is InputEventMouseButton:
		return Column.KEYS
	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		return Column.PAD
	return -1


## What `action` is bound to in `column` now: the override, else the default.
func event_of(action: StringName, column: Column) -> InputEvent:
	var mine: Dictionary = overrides.get(action, {})
	if mine.has(column):
		return mine[column]
	return default_of(action, column)


## Bind `event` to `action` in its column. Returns the action that gave it up in a swap, or
## &"" if nothing had it. See the class comment.
func bind(action: StringName, event: InputEvent) -> StringName:
	var column := column_of(event)
	if column < 0 or not ACTIONS.has(action):
		return &""
	var clean := normalised(event)
	var before := event_of(action, column)
	if same(before, clean):
		return &""
	var gave := &""
	for other in ACTIONS:
		if other != action and same(event_of(other, column), clean):
			_put(other, column, before)
			gave = other
			break
	_put(action, column, clean)
	return gave


func _put(action: StringName, column: Column, event: InputEvent) -> void:
	var mine: Dictionary = overrides.get(action, {})
	if same(event, default_of(action, column)):
		mine.erase(column)
	else:
		mine[column] = event
	if mine.is_empty():
		overrides.erase(action)
	else:
		overrides[action] = mine


## Everything back to how it shipped.
func reset_all() -> void:
	overrides.clear()


func is_default() -> bool:
	return overrides.is_empty()


## Put these bindings into the InputMap, and tell every device to read it again.
func apply() -> void:
	_snapshot()
	for action in ACTIONS:
		if not InputMap.has_action(action):
			continue
		for column: Column in [Column.KEYS, Column.PAD]:
			for event: InputEvent in InputMap.action_get_events(action):
				if column_of(event) == column:
					InputMap.action_erase_event(action, event)
			var now := event_of(action, column)
			if now != null:
				InputMap.action_add_event(action, now)
	InputDevice.map_generation += 1


# --- Events, compared and named ---

## `event` as a binding: a key by its physical code, a stick by its axis and direction, and
## nothing else about it (no device, no pressure, no modifiers).
static func normalised(event: InputEvent) -> InputEvent:
	if event is InputEventKey:
		var k := InputEventKey.new()
		var key := event as InputEventKey
		k.physical_keycode = key.physical_keycode if key.physical_keycode != KEY_NONE else key.keycode
		# Every binding is for all devices, as project.godot's are: the InputMap matches on the
		# device, and a fresh event says 0.
		k.device = -1
		return k
	if event is InputEventMouseButton:
		var m := InputEventMouseButton.new()
		m.button_index = (event as InputEventMouseButton).button_index
		m.device = -1
		return m
	if event is InputEventJoypadButton:
		var b := InputEventJoypadButton.new()
		b.button_index = (event as InputEventJoypadButton).button_index
		b.device = -1
		return b
	if event is InputEventJoypadMotion:
		var a := InputEventJoypadMotion.new()
		a.axis = (event as InputEventJoypadMotion).axis
		a.axis_value = 1.0 if (event as InputEventJoypadMotion).axis_value >= 0.0 else -1.0
		a.device = -1
		return a
	return null


static func same(a: InputEvent, b: InputEvent) -> bool:
	if a == null or b == null:
		return a == b
	if a is InputEventKey and b is InputEventKey:
		return _physical(a as InputEventKey) == _physical(b as InputEventKey)
	if a is InputEventMouseButton and b is InputEventMouseButton:
		return (a as InputEventMouseButton).button_index == (b as InputEventMouseButton).button_index
	if a is InputEventJoypadButton and b is InputEventJoypadButton:
		return (a as InputEventJoypadButton).button_index == (b as InputEventJoypadButton).button_index
	if a is InputEventJoypadMotion and b is InputEventJoypadMotion:
		var x := a as InputEventJoypadMotion
		var y := b as InputEventJoypadMotion
		return x.axis == y.axis and signf(x.axis_value) == signf(y.axis_value)
	return false


static func _physical(key: InputEventKey) -> Key:
	return key.physical_keycode if key.physical_keycode != KEY_NONE else key.keycode


## Whether `event` is a press a capture may take for `column`.
static func takes(event: InputEvent, column: Column) -> bool:
	if column == Column.KEYS:
		if event is InputEventKey:
			return (event as InputEventKey).pressed and not (event as InputEventKey).echo
		if event is InputEventMouseButton:
			return (event as InputEventMouseButton).pressed \
				and MOUSE_BUTTONS.has((event as InputEventMouseButton).button_index)
		return false
	if event is InputEventJoypadButton:
		return (event as InputEventJoypadButton).pressed
	if event is InputEventJoypadMotion:
		return absf((event as InputEventJoypadMotion).axis_value) >= AXIS_TAKE
	return false


const PAD_NAMES := {
	"xbox": {JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y",
		JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB", JOY_BUTTON_BACK: "Back",
		JOY_BUTTON_START: "Start", JOY_BUTTON_GUIDE: "Guide", JOY_BUTTON_LEFT_STICK: "LS",
		JOY_BUTTON_RIGHT_STICK: "RS"},
	"playstation": {JOY_BUTTON_A: "Cross", JOY_BUTTON_B: "Circle", JOY_BUTTON_X: "Square",
		JOY_BUTTON_Y: "Triangle", JOY_BUTTON_LEFT_SHOULDER: "L1", JOY_BUTTON_RIGHT_SHOULDER: "R1",
		JOY_BUTTON_BACK: "Select", JOY_BUTTON_START: "Options", JOY_BUTTON_GUIDE: "PS",
		JOY_BUTTON_LEFT_STICK: "L3", JOY_BUTTON_RIGHT_STICK: "R3"},
}
const DPAD := {JOY_BUTTON_DPAD_UP: "D-pad up", JOY_BUTTON_DPAD_DOWN: "D-pad down",
	JOY_BUTTON_DPAD_LEFT: "D-pad left", JOY_BUTTON_DPAD_RIGHT: "D-pad right"}


## What a binding reads as: "W", "Left click", "RB", "Right stick left", "RT". `family` is the
## pad's ("xbox" or "playstation", [Glyphs]); empty for no binding at all.
static func name_of(event: InputEvent, family := "xbox") -> String:
	if event == null:
		return ""
	if event is InputEventKey:
		var physical := _physical(event as InputEventKey)
		# The key this layout puts there, where the display server can say (a headless one cannot).
		var shown := KEY_NONE
		if DisplayServer.get_name() != "headless":
			shown = DisplayServer.keyboard_get_keycode_from_physical(physical)
		var text := OS.get_keycode_string(shown if shown != KEY_NONE else physical)
		return text if text != "" else "Key %d" % physical
	if event is InputEventMouseButton:
		match (event as InputEventMouseButton).button_index:
			MOUSE_BUTTON_LEFT:
				return "Left click"
			MOUSE_BUTTON_RIGHT:
				return "Right click"
			MOUSE_BUTTON_MIDDLE:
				return "Middle click"
			MOUSE_BUTTON_XBUTTON1:
				return "Mouse 4"
			MOUSE_BUTTON_XBUTTON2:
				return "Mouse 5"
		return "Mouse %d" % (event as InputEventMouseButton).button_index
	var names: Dictionary = PAD_NAMES.get(family, PAD_NAMES.xbox)
	if event is InputEventJoypadButton:
		var button := (event as InputEventJoypadButton).button_index
		return names.get(button, DPAD.get(button, "Button %d" % button))
	if event is InputEventJoypadMotion:
		var motion := event as InputEventJoypadMotion
		var up := motion.axis_value < 0.0
		# "LS left" rather than "Left stick left": the Bindings page is two columns of these, and
		# the long form widened its buttons out of line (seen in a shot).
		match motion.axis:
			JOY_AXIS_LEFT_X:
				return "LS %s" % ("left" if up else "right")
			JOY_AXIS_LEFT_Y:
				return "LS %s" % ("up" if up else "down")
			JOY_AXIS_RIGHT_X:
				return "RS %s" % ("left" if up else "right")
			JOY_AXIS_RIGHT_Y:
				return "RS %s" % ("up" if up else "down")
			JOY_AXIS_TRIGGER_LEFT:
				return "L2" if family == "playstation" else "LT"
			JOY_AXIS_TRIGGER_RIGHT:
				return "R2" if family == "playstation" else "RT"
		return "Axis %d" % motion.axis
	return ""


## The key to name in a prompt, "ENTER — READY": this action's keyboard binding, or its pad one
## for a pad player. Upper case, as the HUD writes it.
func prompt(action: StringName, pad := false, family := "xbox") -> String:
	var event := event_of(action, Column.PAD if pad else Column.KEYS)
	var text := name_of(event, family)
	return text.to_upper() if text != "" else "?"


# --- The file ---

## Plain data for JSON: only the overrides, each as a small dictionary, or {"none": true} for an
## action deliberately left with nothing in that column.
func to_dict() -> Dictionary:
	var out := {}
	for action: StringName in overrides:
		var mine: Dictionary = overrides[action]
		var entry := {}
		for column: int in mine:
			entry["keys" if column == Column.KEYS else "pad"] = event_to_dict(mine[column])
		out[String(action)] = entry
	return out


static func from_dict(data: Dictionary) -> Bindings:
	var out := Bindings.new()
	for action in ACTIONS:
		var entry: Variant = data.get(String(action), null)
		if not (entry is Dictionary):
			continue
		for pair: Array in [["keys", Column.KEYS], ["pad", Column.PAD]]:
			if not (entry as Dictionary).has(pair[0]):
				continue
			var raw: Variant = (entry as Dictionary)[pair[0]]
			if not (raw is Dictionary):
				continue
			var event := event_from_dict(raw as Dictionary)
			# A binding of the wrong kind for its column (a pad button under keys) is not one.
			if event != null and column_of(event) != pair[1]:
				continue
			if event == null and not bool((raw as Dictionary).get("none", false)):
				continue
			out._put(action, pair[1], event)
	return out


static func event_to_dict(event: InputEvent) -> Dictionary:
	if event is InputEventKey:
		return {"key": int(_physical(event as InputEventKey))}
	if event is InputEventMouseButton:
		return {"mouse": int((event as InputEventMouseButton).button_index)}
	if event is InputEventJoypadButton:
		return {"button": int((event as InputEventJoypadButton).button_index)}
	if event is InputEventJoypadMotion:
		var motion := event as InputEventJoypadMotion
		return {"axis": int(motion.axis), "sign": 1 if motion.axis_value >= 0.0 else -1}
	return {"none": true}


## Type-checked, like every reader of a file a person may edit; anything unreadable is null.
static func event_from_dict(data: Dictionary) -> InputEvent:
	if _int(data.get("key")) > 0:
		var k := InputEventKey.new()
		k.physical_keycode = _int(data.get("key")) as Key
		k.device = -1
		return k
	if MOUSE_BUTTONS.has(_int(data.get("mouse"))):
		var m := InputEventMouseButton.new()
		m.button_index = _int(data.get("mouse")) as MouseButton
		m.device = -1
		return m
	var button := _int(data.get("button"))
	if button >= 0 and button < JOY_BUTTON_SDL_MAX:
		var b := InputEventJoypadButton.new()
		b.button_index = button as JoyButton
		b.device = -1
		return b
	var axis := _int(data.get("axis"))
	if axis >= 0 and axis < JOY_AXIS_SDL_MAX:
		var a := InputEventJoypadMotion.new()
		a.axis = axis as JoyAxis
		a.axis_value = -1.0 if _int(data.get("sign")) < 0 else 1.0
		a.device = -1
		return a
	return null


static func _int(value: Variant) -> int:
	return int(value) if value is int or value is float else -1


func describe() -> String:
	if overrides.is_empty():
		return "bindings as shipped"
	var parts := PackedStringArray()
	for action: StringName in overrides:
		for column: int in overrides[action]:
			var event: InputEvent = overrides[action][column]
			parts.append("%s=%s" % [action, name_of(event) if event != null else "none"])
	return "bindings: " + ", ".join(parts)
