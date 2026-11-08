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

## Host a match on this machine. [param practice] fills the other lane with a
## target rider instead of waiting for somebody.
signal host_requested(practice: bool)
## Join the host at [param address].
signal join_requested(address: String)

@onready var _ammo: OptionButton = $Backdrop/Panel/Rules/Ammo/Choice
@onready var _rounds: SpinBox = $Backdrop/Panel/Rules/Rounds/Value
@onready var _wins: SpinBox = $Backdrop/Panel/Rules/Wins/Value
## Riders a team: the 1v1 duel or docs/DESIGN.md's 2v2 (M5). A choice and not a
## tuning number, which is why it sits here with the ammunition rule.
@onready var _teams: OptionButton = $Backdrop/Panel/Rules/Teams/Choice
@onready var _address: LineEdit = $Backdrop/Panel/Ride/JoinRow/Address
@onready var _host_button: Button = $Backdrop/Panel/Ride/Host
@onready var _practice_button: Button = $Backdrop/Panel/Ride/Practice
@onready var _join_button: Button = $Backdrop/Panel/Ride/JoinRow/Join
@onready var _note: Label = $Backdrop/Panel/Note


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

	_host_button.pressed.connect(func() -> void: host_requested.emit(false))
	_practice_button.pressed.connect(func() -> void: host_requested.emit(true))
	_join_button.pressed.connect(_emit_join)
	# Enter in the address field joins, which is what anyone typing an address
	# is about to do anyway.
	_address.text_submitted.connect(func(_text: String) -> void: _emit_join())
	_on_ammo_selected(_ammo.selected)


func _emit_join() -> void:
	join_requested.emit(_address.text.strip_edges())


## Show the rules the match will be played under, as the command line left them.
func show_rules(rules: MatchRules) -> void:
	if rules == null:
		return
	_ammo.select(maxi(0, _ammo.get_item_index(int(rules.ammo_mode))))
	_rounds.value = rules.rounds_per_pass
	_wins.value = rules.rounds_to_win
	_teams.select(maxi(0, _teams.get_item_index(rules.team_size)))
	_on_ammo_selected(_ammo.selected)
	_on_teams_selected(_teams.selected)


## The rules as the panel now stands. [Boot] reads this when a button is
## pressed, rather than the panel writing into anything.
func rules() -> MatchRules:
	return MatchRules.of(_ammo.get_item_id(_ammo.selected) as MatchRules.AmmoMode,
		int(_rounds.value), int(_wins.value), _teams.get_item_id(_teams.selected))


func show_address(address: String) -> void:
	_address.text = address


func set_busy(busy: bool) -> void:
	for button: Button in [_host_button, _practice_button, _join_button]:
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
