extends Node
## What the menus remember across a match (M14, docs/UI_FLOW.md §1, §4): an autoload, because
## changing scenes carries nothing and the main menu is freed the moment a match starts.
##
## [b]The route[/b] is the keys of every page that was up when a match was launched; leaving the
## match rebuilds that stack, so "one more" is a single press (decided at Start M14). [b]The
## note[/b] is something the page on top must say when it comes back - a failed join's reason,
## which docs/UI_FLOW.md §4.3 asks to land on the Join page rather than strand the player in an
## empty arena. [b]The main menu's focus[/b] is the button last used this session.
##
## No class_name: an autoload is reached by its name, MenuMemory.

## Page keys, outermost first.
var route := PackedStringArray()
## The name of the row that had the focus on the top page when the match was launched.
var focus := ""
## Said by the top page when the route is rebuilt, then forgotten.
var note := ""
## The main menu button last used, by its id.
var main_focus := "ride_alone"
## The intro played this session. It plays once per launch of the game, never on the way back.
var intro_played := false
## Times the player has backed out of Rage Quit this session (the smug button).
var rage_quit_backs := 0
## The device that has been driving the menus: {"kind", "pad"} as InputDevice specs it.
var menu_device := {"kind": InputDevice.Kind.KEYBOARD, "pad": -1}
## Who squired up on the Same Couch page, for its rules page to ride with.
var couch_devices: Array = []
## The devices the last match was launched with, for a roster rebuilt on the way back.
var last_devices: Array = []
## A ride to start as soon as the menus are back (M23): a Steam invite taken during a match left
## it - by Withdraw, Save & Quit or Leave, as the match's own way out - to join from here.
var pending_launch := {}
## The command line's own session (--host, --join, --solo) has been started once already, so
## coming back from it lands in the menus rather than starting it again.
var auto_done := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


## The menus' caches live in statics (the theme, the fonts, the scaled art); let them go with
## the process, or Godot reports each as still in use at exit.
func _exit_tree() -> void:
	UiKit.forget()
	Glyphs.forget()
	Lines.forget()
	SoundBank.forget()
	MenuPages.launch = Callable()
	MenuPages.settings = null
	MenuPages.store = null
	SettingsApply.current = null
	UiKit.settings = null


func _input(event: InputEvent) -> void:
	# Whoever is driving the menus is who rides a Duel: a player who picked it on a pad should
	# not arrive steering with the keyboard (docs/UI_FLOW.md §1, "pad, keyboard and mouse").
	if event is InputEventJoypadButton and (event as InputEventJoypadButton).pressed:
		menu_device = {"kind": InputDevice.Kind.PAD, "pad": event.device}
	elif event is InputEventJoypadMotion and absf((event as InputEventJoypadMotion).axis_value) > 0.6:
		menu_device = {"kind": InputDevice.Kind.PAD, "pad": event.device}
	elif (event is InputEventKey and (event as InputEventKey).pressed) \
			or (event is InputEventMouseButton and (event as InputEventMouseButton).pressed):
		menu_device = {"kind": InputDevice.Kind.KEYBOARD, "pad": -1}


## Remember where to come back to, and take the note that goes with it.
func leave_from(keys: PackedStringArray, focused := "") -> void:
	route = keys
	focus = focused


## Come back to `keys` with `text` said on arrival (a failed join).
func return_to(keys: PackedStringArray, text: String) -> void:
	route = keys
	note = text


## Take the note, once.
func take_note() -> String:
	var out := note
	note = ""
	return out
