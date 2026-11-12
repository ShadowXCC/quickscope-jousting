extends Control
class_name Lobby
## The menu a match is started from: who to play, and under what rules.
##
## docs/DESIGN.md's project structure has asked for this since the plan, and
## three files have carried a note saying M4 would bring it - [MatchRules]
## ("there is no lobby yet (M4), so for now the choice arrives on the command
## line"), [NetClock] and [Boot]. This is it.
##
## [b]It decides, and then gets out of the way.[/b] The lobby does not bring the
## session up and never touches the network: it collects a choice and emits it.
## [Boot] is what acts on it, and the arena is what starts the session, because
## netfox begins replicating the moment the host's clock runs and addresses
## state by node path - so the scene holding the replicated nodes has to be the
## one that connects. See [method NetClock.request_host].
##
## [b]The command line still works, and still wins.[/b] Every flag [Boot]
## understands does what it always did, and a flag that names a rule is shown
## here rather than silently overridden - so a harness run and a hand-started
## match are the same match, and a playtest can see which one it is in.
##
## Readiness is not here. A lobby that held both players until they pressed
## something would need the session up to know there were two of them, which is
## the arena's job; so the arena asks, on the line, where the other rider is
## visible. See [member MatchSim.require_ready].
##
## [b]Who is at this machine [i]is[/i] here (M6), and it has to be.[/b] How many
## people are on the sofa cannot be discovered from the network, the command line
## or the arena - the only evidence is somebody pressing something before the
## match starts, and this is the only screen there is to press it on. So the
## panel carries a roster of devices: see [method devices].

## Host a match on this machine. [param practice] fills every empty chair with
## whatever bot the panel names, instead of waiting for somebody.
signal host_requested(practice: bool)
## Join the host at [param address].
signal join_requested(address: String)
## Open the [Armory]: paint and the record (M8). The lobby does not own that
## screen either - it asks, like it asks for a match.
signal armory_requested()

@onready var _ammo: OptionButton = $Backdrop/Panel/Rules/Ammo/Choice
@onready var _rounds: SpinBox = $Backdrop/Panel/Rules/Rounds/Value
@onready var _wins: SpinBox = $Backdrop/Panel/Rules/Wins/Value
## Riders a team: the 1v1 duel or docs/DESIGN.md's 2v2 (M5). A choice and not a
## tuning number, which is why it sits here with the ammunition rule.
@onready var _teams: OptionButton = $Backdrop/Panel/Rules/Teams/Choice
## What fills a chair nobody is in (M7), and whether the standing dummies are
## out. Both are rules rather than tuning - a choice made once, before anyone
## rides - which is why they sit here with the supply and the team size.
@onready var _bots: OptionButton = $Backdrop/Panel/Rules/Bots/Choice
@onready var _range: CheckBox = $Backdrop/Panel/Rules/Range/Value
## Whether the supply is lifted. A rule for the same reason the rest are, and
## the one most often wanted for drilling - see [member MatchRules.free_ammunition].
@onready var _free_ammo: CheckBox = $Backdrop/Panel/Rules/FreeAmmo/Value
@onready var _address: LineEdit = $Backdrop/Panel/Ride/JoinRow/Address
@onready var _host_button: Button = $Backdrop/Panel/Ride/Host
@onready var _practice_button: Button = $Backdrop/Panel/Ride/Practice
@onready var _join_button: Button = $Backdrop/Panel/Ride/JoinRow/Join
@onready var _armory_button: Button = $Backdrop/Panel/Ride/Armory
@onready var _note: Label = $Backdrop/Panel/Note
@onready var _player_lines: Array[Label] = [
	$Backdrop/Panel/Players/One, $Backdrop/Panel/Players/Two,
]

## The devices claimed so far, in slot order.
##
## [b]Slot 0 starts as the keyboard and mouse, and can be freed.[/b] Somebody who
## opened the game and clicked Host is holding a mouse, so the common case needs
## no ceremony at all: start, press a pad button if there are two of you, ride.
## Two players on two pads is the case that needs the extra step - P frees the
## keyboard, and then both pads claim - and it is the rarer one.
var _devices: Array[InputDevice] = []
## Every device that could be claimed, kept as children so the tree frees them.
var _offered: Array[InputDevice] = []

## This screen's voice (v0.13.3). Silent until [Boot] hands over a mixer,
## which it does not do on a headless run.
var _sound := UiSound.through(null)


func _ready() -> void:
	# In the order MatchRules declares them, so the index is the enum value and
	# neither side has to keep a mapping.
	_ammo.clear()
	for mode: int in [MatchRules.AmmoMode.FIXED_PER_PASS, MatchRules.AmmoMode.DRIP_CARRY,
			MatchRules.AmmoMode.DRIP_STRICT]:
		_ammo.add_item(MatchRules.mode_name(mode), mode)
	_ammo.item_selected.connect(_on_ammo_selected)

	# The id is the number of riders, so neither side keeps a mapping.
	_teams.clear()
	_teams.add_item("1v1 — the duel", 1)
	_teams.add_item("2v2 — a second on each horse", 2)
	_teams.item_selected.connect(_on_teams_selected)

	# In the order they get harder, which is the order somebody reading the list
	# expects. The item's metadata is the key, so neither side keeps a mapping -
	# the same trick the ammunition and team rows use with their ids.
	_bots.clear()
	for key: String in ["dummy", "mobile", "squire", "knight", "champion"]:
		_bots.add_item(_bot_label(key))
		_bots.set_item_metadata(_bots.item_count - 1, key)
	_bots.item_selected.connect(_on_bot_selected)
	_range.toggled.connect(_on_range_toggled)
	_free_ammo.toggled.connect(_on_free_ammo_toggled)
	# Every row that changes a rule says so (v0.13.3). A dropdown and a check
	# box are both a choice made, which is what the confirm sound is for; there
	# is no focus ring on this screen to walk, so there is nothing for the move
	# sound to mark.
	for chooser: OptionButton in [_ammo, _teams, _bots]:
		chooser.item_selected.connect(_sound.chose)
	for box: CheckBox in [_range, _free_ammo]:
		box.toggled.connect(_sound.chose)

	_host_button.pressed.connect(func() -> void: host_requested.emit(false))
	_practice_button.pressed.connect(func() -> void: host_requested.emit(true))
	_join_button.pressed.connect(_emit_join)
	_armory_button.pressed.connect(func() -> void: armory_requested.emit())
	# Enter in the address field joins, which is what anyone typing an address
	# is about to do anyway.
	_address.text_submitted.connect(func(_text: String) -> void: _emit_join())
	_sound.press([_host_button, _practice_button, _join_button, _armory_button])
	_address.text_submitted.connect(_sound.chose)
	_on_ammo_selected(_ammo.selected)
	_build_roster()


# --- Who is at this machine ---

## Offer every device, and seat the keyboard in slot 0.
func _build_roster() -> void:
	for device: InputDevice in InputDevice.available():
		add_child(device)
		_offered.append(device)
		if device.is_keyboard():
			_devices.append(device)
	_refresh_players()


## Watch for a device asking in or out.
##
## [b]Polled rather than driven by [method _input], because a device is the
## question here.[/b] An [InputEvent] arriving at this Control has already been
## flattened into the action map, which is exactly what cannot tell two pads
## apart - and telling them apart is the whole job. See [InputDevice].
func _process(_delta: float) -> void:
	var changed := false
	for device: InputDevice in _offered:
		if not device.is_connected_device():
			# A pad pulled out of the machine gives up its chair, or a player
			# who has gone would hold a slot nobody can drive.
			changed = _release(device) or changed
			continue
		var seated := _seat_of(device) >= 0
		if seated and device.wants_out():
			changed = _release(device) or changed
		elif not seated and device.wants_in():
			changed = _claim(device) or changed
	if changed:
		_refresh_players()


func _seat_of(device: InputDevice) -> int:
	for slot in _devices.size():
		if _devices[slot].same_as(device):
			return slot
	return -1


func _claim(device: InputDevice) -> bool:
	if _devices.size() >= Hitboxes.SEATS_PER_MOUNT:
		say("Two players a machine. P frees the keyboard.")
		return false
	_devices.append(device)
	return true


func _release(device: InputDevice) -> bool:
	var slot := _seat_of(device)
	if slot < 0:
		return false
	_devices.remove_at(slot)
	return true


func _refresh_players() -> void:
	for slot in _player_lines.size():
		var line := _player_lines[slot]
		if slot < _devices.size():
			line.text = "%d  %s" % [slot + 1, _devices[slot].describe()]
			line.modulate.a = 1.0
		elif slot == _devices.size():
			line.text = "%d  press a pad button to join" % (slot + 1)
			line.modulate.a = 0.7
		else:
			line.text = ""


## Seat the players the command line asked for.
##
## [b]The flags set the starting state and the panel is the authority, which is
## exactly how the rules work.[/b] Without this, [code]--players=2[/code] on a
## machine with a window was silently ignored: the panel built its own roster
## from whoever had pressed something, which at that point was nobody, and
## [method devices] handed back one keyboard. An unattended profiling run then
## measured a single viewport while reporting that it had asked for two.
##
## A pad named by a flag that is not plugged in is still seated. It drives
## nothing, which is the honest outcome - the alternative is quietly giving that
## chair to somebody else's keyboard.
func show_devices(specs: Array) -> void:
	if specs.is_empty():
		return
	_devices.clear()
	for spec: Dictionary in specs:
		var wanted := InputDevice.from_spec(spec as Dictionary)
		var offered := _offer(wanted)
		if not _devices.any(func(d: InputDevice) -> bool: return d.same_as(offered)):
			_devices.append(offered)
	_refresh_players()


## The offered device matching [param wanted], adding it to the roster if this
## machine did not report it - a pad can be plugged in after the menu is up, or
## named by a flag and not present at all.
func _offer(wanted: InputDevice) -> InputDevice:
	for device: InputDevice in _offered:
		if device.same_as(wanted):
			wanted.free()
			return device
	add_child(wanted)
	_offered.append(wanted)
	return wanted


## The devices the players at this machine are holding, in slot order, as specs
## the arena can rebuild. [Boot] reads this when a button is pressed.
##
## Never empty: a machine with nobody claimed is somebody who started the game
## with a mouse and clicked Host, and leaving them with no rider would be a
## panel punishing them for not reading it.
func devices() -> Array:
	var specs: Array = []
	for device: InputDevice in _devices:
		specs.append(device.to_spec())
	if specs.is_empty():
		specs.append({"kind": InputDevice.Kind.KEYBOARD, "pad": -1})
	return specs


func _emit_join() -> void:
	join_requested.emit(_address.text.strip_edges())


## Show the rules the match will be played under, as the command line left them.
## The mixer this screen clicks through (v0.13.3), from [Boot].
func sound(mixer: AudioMixer) -> void:
	_sound.use(mixer)


func show_rules(rules: MatchRules) -> void:
	if rules == null:
		return
	_ammo.select(maxi(0, _ammo.get_item_index(int(rules.ammo_mode))))
	_rounds.value = rules.rounds_per_pass
	_wins.value = rules.rounds_to_win
	_teams.select(maxi(0, _teams.get_item_index(rules.team_size)))
	_select_bot(rules.bot_key)
	_range.button_pressed = rules.practice_range
	_free_ammo.button_pressed = rules.free_ammunition
	_on_ammo_selected(_ammo.selected)
	_on_teams_selected(_teams.selected)


func _select_bot(key: String) -> void:
	for i in _bots.item_count:
		if str(_bots.get_item_metadata(i)) == key:
			_bots.select(i)
			return
	_bots.select(0)


func _bot_key() -> String:
	var index := _bots.selected
	if index < 0 or index >= _bots.item_count:
		return "mobile"
	return str(_bots.get_item_metadata(index))


## What each choice is, in one line. Short, because a menu is read at a glance.
static func _bot_label(key: String) -> String:
	match key:
		"dummy":
			return "dummies — ride, nothing else"
		"mobile":
			return "mobile — weave, no rifle"
		"squire":
			return "squire — shoots back, loosely"
		"knight":
			return "knight — a real duel"
		_:
			return "champion — takes the head"


## Say what the choice means while there is still time to change it. A firing
## bot in an empty chair is a different match from a target, and somebody who
## picked one by accident should find out here rather than at 140 m.
func _on_bot_selected(_index: int) -> void:
	var key := _bot_key()
	if key == "dummy" or key == "mobile":
		say("Empty chairs ride and never fire.")
	else:
		say("Empty chairs shoot back at %s." % key)


func _on_range_toggled(on: bool) -> void:
	say("Dummies stand off the rails at each pass range." if on else "")


## Say what lifting the supply costs, while there is still time to change it.
## The ammunition rule above stops meaning anything with this on, and somebody
## who ticked it to practise should know that before they ride rather than at
## 140 m wondering why the drip never bit.
func _on_free_ammo_toggled(on: bool) -> void:
	say("The trigger never comes up empty. The supply rule is ignored." if on else "")


## The rules as the panel now stands. [Boot] reads this when a button is
## pressed, rather than the panel writing into anything.
func rules() -> MatchRules:
	return MatchRules.of(_ammo.get_item_id(_ammo.selected) as MatchRules.AmmoMode,
		int(_rounds.value), int(_wins.value), _teams.get_item_id(_teams.selected),
		_bot_key(), _range.button_pressed, _free_ammo.button_pressed)


func show_address(address: String) -> void:
	_address.text = address


func set_busy(busy: bool) -> void:
	for button: Button in [_host_button, _practice_button, _join_button, _armory_button]:
		button.disabled = busy


func say(text: String) -> void:
	_note.text = text


## Rounds a pass only means anything under the fixed rule; the drips hand them
## out by distance. Greyed rather than hidden, so the control does not move
## about as the rule changes.
func _on_ammo_selected(index: int) -> void:
	var fixed := _ammo.get_item_id(index) == MatchRules.AmmoMode.FIXED_PER_PASS
	_rounds.editable = fixed
	($Backdrop/Panel/Rules/Rounds as Control).modulate.a = 1.0 if fixed else 0.45


## A 2v2 needs four people, and saying so here saves somebody hosting one alone
## and wondering why their second chair is empty. It is not a bar: an empty chair
## simply rides 2v1 (docs/DESIGN.md), and seats are claimed on the line with the
## number keys rather than in this panel.
func _on_teams_selected(index: int) -> void:
	if _teams.get_item_id(index) > 1:
		say("2v2: four riders, two to a horse. Claim a chair on the line with 1-4.")
	else:
		say("")
