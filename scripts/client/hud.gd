extends CanvasLayer
class_name Hud
## What the player fights with: the score, the pass, the chamber, the condition,
## and a herald who says what just happened.
##
## Distinct from [DebugOverlay], which shows what the netcode is doing. That one
## is evidence for a claim; this one is the game. Nothing here is allowed to be
## the only place a number appears - every reading below is derived from the
## simulation each frame rather than pushed into the HUD by whatever changed it,
## so a HUD that falls behind shows a stale number for one frame instead of a
## wrong number forever.
##
## [b]The register is medieval frame, plain readouts.[/b] docs/DESIGN.md calls the
## tone a sincere medieval world with an MLG-nostalgia meta layer, and that line
## runs straight through a HUD. So the score is heraldic - a pennant a side, won
## pennants filled in the rider's colour - and a herald announces the phases,
## while the numbers a duel actually turns on are left as legible text. The Deck
## is the floor target at 1280x800, which is the other half of that decision.
##
## [b]What it deliberately does not show: the range.[/b] docs/DESIGN.md gives the
## 2v2 second a "range + lead readout on the HUD" as the reward for marking an
## opponent, so putting a live metre count on the 1v1 HUD would sell that role
## before it is built and take the estimation out of a long pass. What is shown
## instead is the pass and the separation it [i]began[/i] at, which is public
## knowledge: the ladder is fixed, both riders know which rung they are on, and
## closing from it is the thing being judged by eye.

## How long a herald's line stays up, in seconds.
@export var herald_time := 2.4
## How long it then takes to fade, in seconds.
@export var herald_fade := 0.6

## A won round, and one still to be ridden.
const PENNANT_SIZE := Vector2(16.0, 26.0)
const PENNANT_EMPTY := Color(0.10, 0.10, 0.12, 0.55)
## One round in the chamber.
const PIP_SIZE := Vector2(22.0, 10.0)
## The width this HUD was laid out against: the Deck's, which is the floor
## target docs/DESIGN.md sets for legibility.
const AUTHORED_WIDTH := 1280.0

var sim: MatchSim

## Which of this machine's players this HUD belongs to.
##
## [b]A HUD reads one player's chamber, and from M6 it has to be told which.[/b]
## It used to follow [member MatchSim.local_rider], which is the right answer on
## any machine with one player and the wrong one on both halves of a
## splitscreen: two HUDs following "the local rider" would both show slot 0's
## ammunition, condition and glass. The score and the pennants are the same on
## both, because those are the team's.
var slot := 0
## Whether this view's player is on a pad, so a prompt names the pad's button (M16).
var pad := false

var _rider: Rider = null
## Pennant rects, by lane, left to right.
var _pennants := {RailsPath.LANE_A: [], RailsPath.LANE_B: []}
## Ammunition pips, left to right.
var _pips: Array[ColorRect] = []
## How much of the authored size this HUD is drawn at.
##
## [b]A splitscreen half is 640 px wide and this HUD was laid out for 1280.[/b]
## Everything in it is anchored, so nothing falls off the screen on its own - but
## a 44 px banner and a 420 px pass readout in half the width are two lines of
## text meeting in the middle. So the whole thing is scaled once, when the view
## is built, rather than re-authored: one number, and the layout keeps the
## proportions a playtest has already looked at. See [method set_ui_scale].
var ui_scale := 1.0

var _herald_left := 0.0
## Put up by a round or a match ending, and cleared when the next one forms.
var _banner := ""
## Whether this match is a lobby room's (M15): the room page owns readiness, so the forming prompt
## stays quiet. Set by the arena.
var in_room := false
## A tourney's match (M20): the director starts and ends it from its pages, so the line offers no
## rematch and asks for no ready press.
var in_tourney := false
## The Long Road's director (M21), for the lives row: "LIVES 3" on the condition line.
var road: RoadDirector

@onready var _round_label: Label = $Score/Round
@onready var _pennants_a: HBoxContainer = $Score/PennantsA
@onready var _pennants_b: HBoxContainer = $Score/PennantsB
@onready var _pass_label: Label = $Pass
@onready var _herald_label: Label = $Herald
@onready var _banner_label: Label = $Banner
@onready var _condition_label: Label = $Condition
@onready var _bolt_label: Label = $Ammo/Bolt
@onready var _pip_row: HBoxContainer = $Ammo/Pips
## The second's line (M5): its own plate and glass, or - for a primary - the
## range its second is reading for it.
@onready var _glass_label: Label = $Glass


func _ready() -> void:
	# Above the scope overlay, which takes layer 1 and says so.
	layer = 2
	_herald_label.text = ""
	_banner_label.text = ""


## Draw this HUD at [param factor] of its authored size.
##
## Called before [method setup], because the pennants and the pips are built
## there and want the scale already applied.
##
## Floored well above nothing: past about two thirds the outlines stop separating
## the text from the arena behind it, which at 500 m is a pale sky and a pale
## rider. A splitscreen half wants roughly 0.78, which is what
## [method for_width] returns for 640 px.
func set_ui_scale(factor: float) -> void:
	factor = clampf(factor, 0.66, 1.0)
	if is_equal_approx(factor, ui_scale):
		return
	var relative := factor / ui_scale
	ui_scale = factor
	for child in get_children():
		if child is Control:
			_scale_control(child as Control, relative)
	_rebuild_pennants()
	_rebuild_pips()


## The scale a view this wide should draw its HUD at.
static func for_width(width: float) -> float:
	return clampf(width / AUTHORED_WIDTH, 0.66, 1.0)


## Scale the offsets, the fonts and the outlines of one control and everything
## under it.
##
## [b]Offsets and not a [member Control.scale].[/b] Scaling the node would scale
## the anchoring with it and pull every readout toward the top left corner;
## these are anchored to four different corners on purpose, and each has to stay
## in its own.
func _scale_control(control: Control, factor: float) -> void:
	control.offset_left *= factor
	control.offset_top *= factor
	control.offset_right *= factor
	control.offset_bottom *= factor
	control.custom_minimum_size *= factor
	if control is Label:
		var label := control as Label
		label.add_theme_font_size_override(&"font_size",
			maxi(10, roundi(label.get_theme_font_size(&"font_size") * factor)))
		label.add_theme_constant_override(&"outline_size",
			maxi(2, roundi(label.get_theme_constant(&"outline_size") * factor)))
	if control is HBoxContainer:
		var box := control as HBoxContainer
		box.add_theme_constant_override(&"separation",
			maxi(2, roundi(box.get_theme_constant(&"separation") * factor)))
	for child in control.get_children():
		if child is Control:
			_scale_control(child as Control, factor)


func setup(p_sim: MatchSim, p_slot: int = 0) -> void:
	sim = p_sim
	slot = p_slot
	_rider = sim.local_riders[slot] if slot < sim.local_riders.size() else null
	sim.local_rider_assigned.connect(_on_local_rider_assigned)
	sim.rules_published.connect(_on_rules_published)
	sim.ready_changed.connect(_on_ready_changed)
	sim.round_started.connect(_on_round_started)
	sim.round_ended.connect(_on_round_ended)
	sim.match_ended.connect(_on_match_ended)
	sim.match_reset.connect(_on_match_reset)
	sim.reform_started.connect(_on_reform_started)
	sim.reform_ended.connect(_on_reform_ended)
	if sim.migration != null:
		sim.migration.migration_started.connect(_on_migration_started)
		sim.migration.migration_failed.connect(_on_migration_failed)
	_rebuild_pennants()
	_rebuild_pips()


## A line from the herald. Short by house style: these are read in the middle of
## a closing pass, by someone looking down a scope.
##
## [b]The line arrives rather than being decided here (M11).[/b] Until M11 the
## HUD worked out its own announcements beside whatever signal had fired, which
## is fine until two land on the same tick and a round chambering wipes out
## "A KILL". [Herald] now decides what is worth saying and how loudly, and this
## method is what shows it. The banner below is still the HUD's, because it is a
## readout of the match's state rather than an announcement about it.
func say(text: String) -> void:
	_herald_label.text = text
	_herald_left = herald_time + herald_fade


func _on_local_rider_assigned(rider: Rider, p_slot: int) -> void:
	if p_slot != slot:
		return
	_rider = rider
	_rebuild_pennants()
	_rebuild_pips()


func _on_rules_published(_rules: MatchRules) -> void:
	# The match length decides how many pennants a side flies, so this has to
	# survive the host changing it - which it does by rebuilding rather than by
	# assuming the first answer was final.
	_rebuild_pennants()
	_rebuild_pips()


func _on_ready_changed(_lanes: Dictionary) -> void:
	_refresh_pennants()


## The host has gone and the clock has stopped (M9).
##
## [b]Said on the banner rather than by the herald, because nothing is
## moving.[/b] The herald fades on a timer driven by frames, and frames keep
## coming - but a line that fades while the match is still frozen would leave a
## player looking at a motionless arena with no explanation. The banner holds
## until something replaces it.
func _on_migration_started() -> void:
	_banner = "HOST LOST — RE-FORMING"
	_banner_label.text = _banner


func _on_migration_failed(_reason: String) -> void:
	_banner = "THE MATCH IS LOST"
	_banner_label.text = _banner


func _on_reform_started(_pass_index: int) -> void:
	_banner = "NEW HOST — HOLD THE LINE"
	_banner_label.text = _banner


func _on_reform_ended(_at_tick: int) -> void:
	_banner = ""
	_banner_label.text = ""


func _on_round_started(_number: int) -> void:
	_banner = ""
	_refresh_pennants()


func _on_round_ended(winner_lane: int, wins: Dictionary) -> void:
	_refresh_pennants()
	if sim.match_over():
		# The match banner is a tick or two away and says more; a round banner
		# here would be replaced before it could be read.
		return
	_banner = "%s — %s" % [
		"ROUND TO YOU" if _is_mine(winner_lane) else "ROUND TO THEM", _score_text(wins)]
	_banner_label.text = _banner


func _on_match_ended(winner_lane: int, wins: Dictionary) -> void:
	_banner = "%s — %s\n%s" % [
		"THE MATCH IS YOURS" if _is_mine(winner_lane) else "THE MATCH IS THEIRS",
		_score_text(wins), _rematch_prompt()]
	_banner_label.text = _banner
	_refresh_pennants()


func _on_match_reset() -> void:
	_banner = ""
	_banner_label.text = ""
	_refresh_pennants()


func _process(delta: float) -> void:
	if sim == null:
		return
	_tick_herald(delta)
	_refresh_pass()
	_refresh_ammo()
	_refresh_glass()
	_refresh_condition()
	_refresh_banner()


func _tick_herald(delta: float) -> void:
	if _herald_left <= 0.0:
		return
	_herald_left = maxf(0.0, _herald_left - delta)
	var alpha := clampf(_herald_left / maxf(0.001, herald_fade), 0.0, 1.0)
	_herald_label.modulate.a = alpha
	if _herald_left <= 0.0:
		_herald_label.text = ""


func _refresh_pass() -> void:
	var entry := sim.flow.at(NetworkTime.tick)
	_round_label.text = "ROUND %d" % entry.round_number
	match entry.phase:
		RoundFlow.PHASE_FORMING:
			_pass_label.text = "THE LISTS ARE SET"
		RoundFlow.PHASE_MATCH_END:
			_pass_label.text = "THE MATCH IS RUN"
		RoundFlow.PHASE_REFORM:
			_pass_label.text = "NEW HOST — PASS %d AGAIN" % (entry.pass_index + 1)
		_:
			# The separation the pass began at, not the gap now. See the class
			# comment: the live range is the second's to sell in M5.
			_pass_label.text = "PASS %d — FROM %.0f m" % [
				entry.pass_index + 1, sim.layout.separation_for_pass(entry.pass_index)]


## The chamber, which a second does not have.
##
## [b]The count is the team's.[/b] M5 decided a pair sharing a horse share their
## ammunition, so these pips are the mount's chamber and both riders are looking
## at the same number. A second sees them too, which is the point: knowing the
## rifle is empty is half of knowing when to put the glass up.
func _refresh_ammo() -> void:
	var visible_ammo := _rider != null
	_pip_row.visible = visible_ammo
	_bolt_label.visible = visible_ammo
	if not visible_ammo:
		return
	var carrying := _rider.holds_rifle_at(NetworkTime.tick)
	# Dimmed rather than hidden for a second: the rounds are still its team's.
	_pip_row.modulate.a = 1.0 if carrying else 0.5
	var rifle := _rider.rifle
	var ammo := rifle.ammo
	for i in _pips.size():
		var pip := _pips[i]
		pip.color = _lane_colour(_rider.lane) if i < ammo else PENNANT_EMPTY
	if not carrying:
		_bolt_label.text = ""
		return
	# [b]Three states, and the order matters.[/b] bolt_remaining_at is 0 while
	# the chamber is spent and the scope is still up, because the cycle has not
	# started - the rifle is waiting on the player, not on itself. So that case
	# is asked first and named for the thing the player has to do, because
	# nobody would guess the rule from a word like SPENT.
	if _rider.spent_and_scoped():
		_bolt_label.text = "UNSCOPE"
	elif _rider.bolt_remaining_at(NetworkTime.tick) > 0:
		_bolt_label.text = "BOLT"
	elif ammo <= 0:
		_bolt_label.text = "EMPTY"
	else:
		_bolt_label.text = ""


## The second's line: what it is holding, or what it is reading for its primary.
##
## [b]Derived, not sent.[/b] A glass reading is a pure function of the second's
## aim, its scope and the poses - all replicated - so the primary's own machine
## works it out from its teammate's state. Nothing about the mark crosses the
## wire, which is the same reason the killcam sends nothing.
func _refresh_glass() -> void:
	if _rider == null or sim == null or _rider.mount == null:
		_glass_label.text = ""
		return
	# While the lists are being set there is no range to read, so the line
	# carries the roster instead.
	var phase := sim.flow.phase_at(NetworkTime.tick)
	if phase == RoundFlow.PHASE_FORMING:
		_glass_label.text = _roster_hint()
		return
	# And once the horses have stopped there is nothing to range: a glass line
	# left up over a killcam says "NO RANGE" across the replay's own caption,
	# which is how it looked in the first 2v2 frames taken on the GPU.
	if not sim.flow.rides_at(NetworkTime.tick):
		_glass_label.text = ""
		return
	var tick := NetworkTime.tick
	var mount: Mount = _rider.mount
	var second := mount.occupant(Hitboxes.SEAT_SECOND) as Rider
	var parts := PackedStringArray()

	if _rider.holds_rifle_at(tick):
		# A primary reads what its second is holding up for it.
		if second != null and second != _rider:
			var reading := Spyglass.read(second, sim.mounts, tick, _rider.tuning)
			if reading.found:
				parts.append("RANGE %.0f m" % reading.range_m)
				if absf(reading.lead_m) >= 0.1:
					parts.append("LEAD %.1f m %s" % [
						absf(reading.lead_m), "RIGHT" if reading.lead_m > 0.0 else "LEFT"])
			elif second.is_alive_at(tick):
				parts.append("NO RANGE")
	else:
		# A second reads its own glass, and is told about its plate.
		var reading := Spyglass.read(_rider, sim.mounts, tick, _rider.tuning)
		if reading.found:
			parts.append("RANGE %.0f m" % reading.range_m)
		elif _rider.glass_up_at(tick):
			parts.append("GLASS UP")
		if not _rider.is_alive_at(tick):
			pass
		elif _rider.shield_intact_at(tick):
			# From M29 the plate moves on the riding keys, so the line names them.
			parts.append("PLATE HELD" if _rider.glass_up_at(tick) else "PLATE %s/%s %s/%s" % [
				key_name(&"ride_sprint", pad), key_name(&"ride_brake", pad),
				key_name(&"ride_left", pad), key_name(&"ride_right", pad)])
		else:
			parts.append("PLATE GONE")
	_glass_label.text = "  ·  ".join(parts)


func _refresh_condition() -> void:
	# The Long Road's lives (M21, docs/UI_FLOW.md §4.12), first on the line.
	var lives := "LIVES %d" % road.run.lives if road != null and road.active and road.run != null else ""
	if _rider == null:
		_condition_label.text = lives
		return
	if not _rider.is_alive():
		_condition_label.text = "  ·  ".join(PackedStringArray([lives, "DOWN"])) if lives != "" else "DOWN"
		return
	var parts := PackedStringArray()
	if lives != "":
		parts.append(lives)
	var wounds := _rider.wounds()
	if wounds > 0:
		# Two wounds is a kill, so one is the only count worth naming - but it
		# is printed from the number rather than assumed, because M5's shield
		# and a graze that stacks would both make a liar of the assumption.
		parts.append("WOUNDED" if wounds == 1 else "WOUNDED ×%d" % wounds)
	var horse := _rider.horse_hits()
	if horse > 0:
		var lame := _rider.mount.horse_mods.lame if _rider.mount != null else 1.0
		parts.append("HORSE %d%%" % roundi((_rider.tuning.speed_scale(0, horse, lame) - 1.0) * 100.0))
	_condition_label.text = "  ·  ".join(parts)


func _refresh_banner() -> void:
	# Between matches the banner is the prompt: the arena is waiting for
	# somebody, and which somebody it is changes as peers arrive and declare
	# themselves. Re-derived every frame rather than pushed by whatever changed,
	# like every other reading here.
	if _banner == "" and sim.flow.phase_at(NetworkTime.tick) == RoundFlow.PHASE_FORMING:
		_banner_label.text = _forming_prompt()
		return
	# The rematch prompt depends on who may press it, and a lane can change
	# hands while the scoreboard is up - so it is re-derived too.
	if _banner == "" or not sim.match_over():
		_banner_label.text = _banner
		return
	_banner_label.text = "%s\n%s" % [_banner.split("\n")[0], _rematch_prompt()]


## What the arena is waiting for, on the line before the first round.
func _forming_prompt() -> String:
	# In a lobby room the Pavilion asks for readiness, and no key on the line answers it (M15).
	if in_room or in_tourney:
		return ""
	if sim.awaiting_ready(slot):
		return _ready_prompt()
	var theirs := RailsPath.opposing_lane(_mine())
	if sim.occupants_of(theirs) == 0:
		return "WAITING FOR A CHALLENGER"
	if not sim.lane_is_ready(theirs):
		return "WAITING FOR THEM"
	return ""


## The roster, while the lists are still being set.
##
## Only in a 2v2: in a duel there is one chair a side and nothing to choose, so
## offering the keys would be noise. Shown on the line rather than in the lobby
## because that is where the other riders are - see
## [method TournamentGrounds._unhandled_input].
##
## [b]On the small line, not appended to the banner.[/b] The first version hung
## it off "ENTER — READY" at 40 px and it ran off both edges of a 1280x800
## screen, which is the resolution docs/DESIGN.md's legibility claims are about -
## found by looking at a screenshot, which is what the manual half of a milestone
## is for.
func _roster_hint() -> String:
	if sim.rules == null or not sim.rules.is_teams():
		return ""
	var chairs := PackedStringArray()
	for i in MatchSim.TARGETS.size():
		var target: int = MatchSim.TARGETS[i]
		var rider := sim.rider_for_target(target)
		var mark := "·"
		if rider != null and rider.is_occupied():
			mark = "×"
			if rider == _rider:
				mark = "YOU"
			elif sim.local_riders.has(rider):
				# The other half of the sofa. Marked apart from a stranger
				# because a couch pair has to be able to see where its partner
				# has sat down before it decides where to sit.
				mark = "P%d" % (sim.local_riders.find(rider) + 1)
		chairs.append("%d %s%s %s" % [
			i + 1,
			RailsPath.lane_name(Hitboxes.lane_of_target(target)).to_upper(),
			Hitboxes.seat_name(Hitboxes.seat_of_target(target)).substr(0, 3).to_upper(),
			mark,
		])
	return "CHAIR  %s" % "   ".join(chairs)


func _rematch_prompt() -> String:
	if in_tourney:
		return ""
	if sim.awaiting_ready(slot):
		return _ready_prompt()
	if NetClock.is_server:
		return "%s — RIDE AGAIN" % key_name(&"ride_reset", pad)
	# A dedicated server has no host to wait for, and rides one match (M24; M26 brings REMATCH).
	if NetClock.requested_ticket != "":
		return ""
	return "WAITING FOR THE HOST"


## What to press to ready up, named as narrowly as the situation allows.
##
## [b]The prompt tells the truth about which keys actually work.[/b] When this is
## the only chair here still waiting, anything answers it - so promising one
## particular key would be underselling it, and a player who tries another and
## sees nothing learns the wrong thing. With a sofa's second chair still waiting
## the press has to be routed to a device, so the named key is the only one that
## can work and the prompt says so. See
## [method MatchSim.sole_awaiting_slot].
func _ready_prompt() -> String:
	return "ANY KEY — READY" if sim.sole_awaiting_slot() == slot \
		else "%s — READY" % key_name(&"match_ready", pad)


## What `action` is bound to, as a prompt names it (M16): the pad's binding for a pad player when
## it has one, else the keyboard's. Rebinding is what made this a lookup - it was "ENTER".
static func key_name(action: StringName, on_pad: bool) -> String:
	if on_pad and SettingsApply.bindings.event_of(action, Bindings.Column.PAD) != null:
		return SettingsApply.prompt(action, true)
	return SettingsApply.prompt(action, false)


# --- The score, as pennants ---

func _rebuild_pennants() -> void:
	var target := sim.rules.rounds_to_win if sim != null and sim.rules != null else 3
	for lane: int in [RailsPath.LANE_A, RailsPath.LANE_B]:
		var row: HBoxContainer = _pennants_a if _is_mine(lane) else _pennants_b
		var rects: Array = _pennants[lane]
		for rect: ColorRect in rects:
			rect.queue_free()
		rects.clear()
		for i in target:
			var rect := ColorRect.new()
			rect.custom_minimum_size = PENNANT_SIZE * ui_scale
			# Otherwise a box in an HBoxContainer is stretched to the row's
			# height and the pennants become bars.
			rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			rect.color = PENNANT_EMPTY
			row.add_child(rect)
			rects.append(rect)
		_pennants[lane] = rects
	# The local rider flies on the left, so the two rows swap when a lane is
	# assigned. Moving the nodes rather than re-colouring keeps "yours is the
	# left one" true even before a lane arrives.
	_refresh_pennants()


func _refresh_pennants() -> void:
	if sim == null:
		return
	for lane: int in [RailsPath.LANE_A, RailsPath.LANE_B]:
		var wins := int(sim.round_wins.get(lane, 0))
		var rects: Array = _pennants[lane]
		for i in rects.size():
			(rects[i] as ColorRect).color = _lane_colour(lane) if i < wins else PENNANT_EMPTY
	# A lane still waiting on its rider is dimmed, which is how the prompt to
	# press Ready is made to point at somebody.
	_pennants_a.modulate.a = 1.0 if _lane_present(_mine()) else 0.45
	_pennants_b.modulate.a = 1.0 if _lane_present(RailsPath.opposing_lane(_mine())) else 0.45


func _lane_present(lane: int) -> bool:
	if sim == null:
		return false
	if sim.flow.phase_at(NetworkTime.tick) != RoundFlow.PHASE_FORMING:
		return true
	return sim.occupants_of(lane) > 0 and sim.lane_is_ready(lane)


func _rebuild_pips() -> void:
	for pip in _pips:
		pip.queue_free()
	_pips.clear()
	# A full chamber, not the cap (v0.20.2): seven pips with two never lit would read as two short.
	# M22: this rider's lane's, with the carrier's chamber gear.
	var cap := (sim.chamber_size(_rider.lane) if _rider != null else sim.chamber_size()) if sim != null \
		else MatchRules.STANDARD_ROUNDS
	for i in cap:
		var pip := ColorRect.new()
		pip.custom_minimum_size = PIP_SIZE * ui_scale
		pip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		pip.color = PENNANT_EMPTY
		_pip_row.add_child(pip)
		_pips.append(pip)


func _lane_colour(lane: int) -> Color:
	return MountView.colour_of(lane)


## The lane this machine is riding, falling back to A so the HUD has a side to
## arrange itself around before an assignment arrives.
func _mine() -> int:
	return _rider.lane if _rider != null else RailsPath.LANE_A


func _is_mine(lane: int) -> bool:
	return lane == _mine()


## The score with this player's tally first, which is the order the pennants are
## flown in.
func _score_text(wins: Dictionary) -> String:
	var mine := int(wins.get(_mine(), 0))
	var theirs := int(wins.get(RailsPath.opposing_lane(_mine()), 0))
	return "%d:%d" % [mine, theirs]
