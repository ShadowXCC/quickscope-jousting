extends Node
class_name RoadDirector
## Rides a Long Road in one arena (M21, docs/DESIGN.md "The Long Road"): a node at a fixed path in
## every arena, beside the [TourneyDirector], dormant unless the session was launched as a road.
##
## [b]Between stops it records, saves, and sets the next stop up in the same scene[/b] (decided at
## planning): a joust ends, the run counts the deaths and reads what the person's lane carries out
## of it, the save is written, and once the Reckoning and any choice have been read, the ride plays
## and the map comes up with the next spot's world built behind it. A round never forms under a page
## ([member MatchSim.hold_start]).
##
## [b]Lives are the director's[/b] (decided at planning): counted from the deaths the sim reports,
## one a death, either rider's in a 2v2. A last life lost mid-joust ends the joust, and the
## fall-back follows. The sim stays the authority on condition; this reads it at the end of a joust
## and writes the next joust's rules.
##
## [b]Host-decided[/b], like the tourney: everything here runs on the host, which in single player
## is the only peer.

signal changed()

enum Phase { IDLE, MAP, RIDING, RESULTS, CHOICE, TRAVEL, STOP, TOWN, FALLEN, CAPITAL, END }

## The run the next arena rides, handed over by the menus or the command line.
static var pending: RoadRun = null
## Harness only (tools/road_check.sh): plain bots of this tier ride the person's chairs. "a/b" rides
## a until the first town and b after it, so a check can ride a stretch to its town and then fall.
static var pilot := ""
## Harness only: bots of this tier ride the people's own chairs, which stay seated and credited.
static var autoride := ""
## Harness only: swap the couch pair at the first town; YIELD a few seconds into joust N.
static var act_swap := false
## Harness only: a second player (the first pad) takes the knight's seat at the first town.
static var act_take_seat := false
static var act_yield := 0
## Harness only: the lives a fresh run sets off with, 0 for the road's own.
static var start_lives := 0
## Harness only: stop after this many towns, 0 for never.
static var stop_after_towns := 0
## Harness only: a fresh run sets off carrying [wounds, horse hits], so carried condition can be
## seen without waiting on an opponent's aim.
static var start_carry: Array = []
## Harness only: the lives a resumed run has, and its last town's - so a fall can be ridden at once.
static var set_lives := 0
## Harness only: where on the road a fresh run sets off, "s.i" (0-based; i "last" for the gate or
## the capital), empty for the start.
static var start_at := ""
## A second player who took the seat at a town and needs the arena again with their device (M21):
## the menus ride this on their way in.
static var relaunch: RoadRun = null

## How long an unattended run reads each page before pressing on.
const AUTO_READ_SEC := 1.0
const ACT_AFTER_SEC := 4.0
## How long the fall of a last life is watched before the joust is stopped.
const FALL_HOLD_SEC := 1.6

var active := false
var run: RoadRun
var phase := Phase.IDLE
## Jousts ridden this session, saves written and deaths counted: what the check reads.
var ridden := 0
var saves := 0
var deaths := 0

var grounds: Node
var sim: MatchSim
var room: Room
var screen: RoomScreen
var split: SplitscreenManager
var store: LocalProgressionStore
var stats: StatsTracker
var worlds: WorldSwap
var mixer: AudioMixer
var arena: ArenaBuilder
var saved: RoadStore

var _auto := false
var _act_left := -1.0
var _page: MenuPage
var _counted := {}
var _style := {}
var _falling := false
var _fall_left := -1.0
var _felled_by := ""
var _ride: RoadRide
var _ceremony: RoadCeremony
var _names: Array = []
var _titles: Array = []
var _before := {}


func _init() -> void:
	name = "RoadDirector"


func setup(p_grounds: Node, p_sim: MatchSim, p_room: Room, p_screen: RoomScreen,
		p_split: SplitscreenManager, p_store: LocalProgressionStore, p_stats: StatsTracker,
		p_worlds: WorldSwap, p_mixer: AudioMixer, p_arena: ArenaBuilder) -> void:
	grounds = p_grounds
	sim = p_sim
	room = p_room
	screen = p_screen
	split = p_split
	store = p_store
	stats = p_stats
	worlds = p_worlds
	mixer = p_mixer
	arena = p_arena
	if pending == null or not NetClock.is_server:
		return
	run = pending
	pending = null
	active = true
	_auto = NetClock.requested_ready
	saved = RoadStore.beside(store.path if store != null else LocalProgressionStore.FILE)
	sim.match_ended.connect(_on_match_ended)
	sim.shot_resolved.connect(_on_shot)
	sim.round_started.connect(_on_round_started)
	screen.road = self
	_names = NetClock.requested_names.duplicate()
	_titles = NetClock.requested_titles.duplicate()
	if store != null:
		if run.profiles.is_empty():
			for player in run.people():
				run.profiles.append(store.seated(player).id)
		_restore_seats()
		for player in run.profiles.size():
			_before[player] = StatSheet.from_dict(_profile(player).stats.to_dict()) \
				if _profile(player) != null else StatSheet.new()
	if start_lives > 0 and not run.entered:
		run.lives = mini(start_lives, run.cap)
	if start_carry.size() == 2 and not run.entered:
		run.wounds[RoadRun.PRIMARY] = int(start_carry[0])
		run.horse = int(start_carry[1])
	if set_lives > 0 and run.entered:
		run.lives = mini(set_lives, run.cap)
		if not run.snapshot.is_empty():
			run.snapshot["lives"] = run.lives
		print("[road] harness: lives set to %d" % run.lives)
	print("[road] %s · road %s · digest %s" % [run.describe(), run.road.digest(), run.digest()])
	if run.entered:
		print("[road] resumed %s at %s · checkpoint held %s" % [run.digest(), _where(),
			run.snapshot_digest()])
	else:
		run.entered = true
		_note_entered()
		_save()
	apply_lineup()
	match run.phase:
		"town":
			_open_town(false)
		"capital":
			_open_capital()
		"ended":
			_end()
		_:
			_open_map()


## The rules the first joust of a session rides under, for whoever launches the arena: the map's
## stop's, so the world it is built in is the one under the map.
static func first_rules(r: RoadRun) -> MatchRules:
	var stop := r.here_stop()
	if stop == null or not stop.is_joust():
		stop = _first_joust(r)
	var rules := r.rules_for(stop, r.arrival_pick() if r.here == "" else null) if stop != null \
		else MatchRules.of(r.road.config.ammo as MatchRules.AmmoMode, r.road.config.rounds, 2,
			r.road.config.teams, "knight")
	_pilot_chairs(r, rules)
	return rules


static func _first_joust(r: RoadRun) -> Road.Stop:
	for option: Road.Stop in r.options():
		if option.is_joust():
			return option
	return null


## The pilot's tier for where the run is: the first before the first town, the second after.
static func pilot_tier(r: RoadRun) -> String:
	if pilot == "":
		return ""
	var parts := pilot.split("/")
	return parts[0] if parts.size() < 2 or r.towns_reached == 0 else parts[1]


static func _pilot_chairs(r: RoadRun, rules: MatchRules) -> void:
	var tier := pilot_tier(r)
	if tier == "":
		return
	rules.chair_bots[Hitboxes.target_id(RailsPath.LANE_A, Hitboxes.SEAT_PRIMARY)] = tier
	if r.road.config.is_teams() and r.seat == "couch":
		rules.chair_bots[Hitboxes.target_id(RailsPath.LANE_A, Hitboxes.SEAT_SECOND)] = tier


func _process(delta: float) -> void:
	if not active:
		return
	if _fall_left >= 0.0:
		_fall_left -= delta
		if _fall_left < 0.0 and phase == Phase.RIDING:
			_stop_fallen()
	if _act_left >= 0.0 and phase == Phase.RIDING \
			and sim.flow.phase_at(NetworkTime.tick) != RoundFlow.PHASE_FORMING:
		_act_left -= delta
		if _act_left < 0.0:
			print("[road] harness: yield")
			yield_joust()


# --- The pages ---

func _push(page: MenuPage, discord_key := "road_map") -> void:
	screen.stack.clear()
	_page = page
	page.discord = Lines.line("discord", discord_key, "On the Long Road")
	screen.stack.push(page)
	changed.emit()
	if _auto:
		_auto_press(page)


## An unattended run reads each page for a moment and presses its main action.
func _auto_press(page: MenuPage) -> void:
	await get_tree().create_timer(AUTO_READ_SEC).timeout
	if is_instance_valid(page) and page.is_inside_tree() and page == _page \
			and page.has_method(&"press_on"):
		page.call(&"press_on")


func _open_map() -> void:
	phase = Phase.MAP
	var page := RoadMapPage.new()
	page.run = run
	page.people = people_names()
	page.on_ride = _on_map_ride
	page.on_quit = ask_save_and_quit
	_push(page)
	# The next spot's world goes up behind the map (docs/UI_FLOW.md §4.12, "Behind it").
	_preview()
	print("[road] map · %s · %s · %s" % [_where(), run.conditions_line(), _options_line()])


## Build the world the step's stops are ridden in under the map, with its first joust's riders.
func _preview() -> void:
	var stop := run.here_stop()
	if stop == null or not stop.is_joust():
		stop = _first_joust(run)
	if stop == null:
		return
	var rules := run.rules_for(stop, run.arrival_pick() if run.here == "" else null)
	_pilot_chairs(run, rules)
	sim.hold_start = true
	sim.set_rules(rules)
	apply_lineup()
	sim.restart_match()


func _on_map_ride(option: int) -> void:
	if phase != Phase.MAP:
		return
	var stop := run.here_stop()
	if stop == null:
		stop = run.choose(option)
	if stop == null:
		return
	_save()
	print("[road] stop %s · %s · %s · %s" % [stop.key, stop.kind, versus_line(),
		JSON.stringify(run.pick_here().to_dict())])
	if stop.is_joust():
		_prepare(stop)
		_ride_out()
	else:
		_open_stop(stop)


## A stop that is not a joust: an inn rests you, and the rest are shut until M22.
func _open_stop(stop: Road.Stop) -> void:
	phase = Phase.STOP
	var page := RoadStopPage.new()
	page.run = run
	page.stop = stop
	page.people = people_names()
	page.on_rest = func() -> void:
		run.rest()
		print("[road] rested · %s" % run.conditions_line())
		_save()
	page.on_next = func() -> void:
		run.advance()
		_save()
		_after_stop()
	_push(page)


## A stop is behind you: to the town, or down the road to the map.
func _after_stop() -> void:
	match run.phase:
		"town":
			_travel(_open_town.bind(true))
		"capital":
			_ceremony_now()
		_:
			_travel(_open_map)


func _open_town(arriving: bool) -> void:
	phase = Phase.TOWN
	if arriving:
		print("[road] town %s · checkpoint %s · %s" % [run.current().town, run.state_digest(),
			run.describe()])
		if mixer != null:
			mixer.play_flat(SoundBank.FANFARE, AudioMixer.HERALD, -6.0)
	var page := RoadTownPage.new()
	page.run = run
	page.people = people_names()
	page.arriving = arriving
	page.devices = NetClock.requested_devices.size()
	page.on_rest = func() -> void:
		run.rest()
		print("[road] rested · %s" % run.conditions_line())
		_save()
	page.on_seat = _change_seat
	page.on_take_seat = _take_seat_with
	page.on_next = _leave_town
	_push(page, "road_town")
	if _auto and act_swap and arriving and run.road.config.is_teams() and run.people() > 1:
		act_swap = false
		_change_seat("swap")
		page.rebuild_rows(page._body)
	if _auto and act_take_seat and arriving and run.road.config.is_teams() and run.seat == "knight":
		act_take_seat = false
		print("[road] harness: a second player takes the seat")
		_take_seat_with([MenuMemory.menu_device, {"kind": InputDevice.Kind.PAD, "pad": 0}])


func _leave_town() -> void:
	if stop_after_towns > 0 and run.towns_reached >= stop_after_towns:
		print("[road] harness: stopping at the town")
		_save()
		_harness_over()
		return
	run.leave_town()
	_save()
	_open_map()


## THE SECOND SEAT (docs/UI_FLOW.md §4.12): "swap" the couch pair, "knight" hands the seat back to
## the knight waiting at the inn.
func _change_seat(how: String) -> void:
	match how:
		"swap":
			run.swapped = not run.swapped
		"knight":
			run.seat = "knight"
			run.swapped = false
	print("[road] second seat: %s · targets %s" % [how, str(run.targets())])
	_save()
	apply_lineup()


## A second player takes the knight's seat. With their device already in this session the lineup
## seats them; without it the arena is ridden again with both devices (the town is a checkpoint).
func _take_seat_with(devices: Array) -> void:
	run.seat = "couch"
	run.swapped = false
	if store != null and run.profiles.size() < 2:
		run.profiles.append(store.seated(1).id)
	_save()
	if NetClock.requested_devices.size() >= 2:
		apply_lineup()
		print("[road] second seat: couch · targets %s" % str(run.targets()))
		return
	print("[road] second seat: couch · riding again with %d devices" % devices.size())
	relaunch = run
	MenuMemory.last_devices = devices
	_leave(true)


func _open_capital() -> void:
	phase = Phase.CAPITAL
	var page := RoadCapitalPage.new()
	page.run = run
	page.people = people_names()
	page.on_ride_on = func() -> void:
		run.ride_on()
		print("[road] rides on past %s" % run.road.capital)
		_save()
		_travel(_open_map)
	page.on_rest = func() -> void:
		run.end("rest")
		_end()
	_push(page, "road_town")


# --- Riding ---

## Set the stop's joust up under the page: its rules, its chairs, its world.
func _prepare(stop: Road.Stop) -> void:
	var rules := run.rules_for(stop)
	_pilot_chairs(run, rules)
	sim.hold_start = true
	sim.set_rules(rules)
	apply_lineup()
	sim.restart_match()
	_counted.clear()
	_style = {"kills": 0, "headshots": 0, "noscopes": 0, "quickscopes": 0, "long": 0}
	_falling = false
	_fall_left = -1.0
	_felled_by = ""
	print("[road] joust %s · %s · %s · bo%d · carries %s" % [stop.key, stop.kind, versus_line(),
		stop.wins * 2 - 1, JSON.stringify({"wounds": run.wounds, "horse": run.horse})])


## The pages come down and the people on the line are ready.
func _ride_out() -> void:
	screen.stack.clear()
	_page = null
	phase = Phase.RIDING
	ridden += 1
	for slot in sim.local_riders.size():
		sim.set_local_ready(true, slot)
	if autoride != "":
		_autoride()
	sim.hold_start = false
	if sim.can_start():
		sim.start_held()
	if act_yield == ridden:
		_act_left = ACT_AFTER_SEC
	changed.emit()


func _on_round_started(number: int) -> void:
	if not active or phase != Phase.RIDING:
		return
	print("[road] round %d · %s · lives %d" % [number, _condition_line(), run.lives])


## Every rider's condition as the round starts, for the check: "A1 w1 · A2 w0 · horseA 1 · B1 w0".
func _condition_line() -> String:
	var parts := PackedStringArray()
	for lane: int in [RailsPath.LANE_A, RailsPath.LANE_B]:
		var mount := sim.mount_for_lane(lane)
		if mount == null:
			continue
		for rider: Rider in mount.seats():
			if rider.is_occupied():
				parts.append("%s%d w%d" % [RailsPath.lane_name(lane), rider.seat + 1, rider.wounds()])
		parts.append("horse%s %d" % [RailsPath.lane_name(lane), mount.horse_hits()])
	return " · ".join(parts)


## A shot landed. A kill of the person's lane costs a life; a kill by it counts toward renown.
func _on_shot(shot: Dictionary) -> void:
	if not active or phase != Phase.RIDING or shot.get("reject", "") != "":
		return
	if int(shot.get("damage", Damage.OUTCOME_NONE)) != Damage.OUTCOME_KILL or int(shot.get("dummy", -1)) >= 0:
		return
	var key := Vector2i(int(shot.get("shooter", -1)), int(shot.get("requested", 0)))
	if _counted.has(key):
		return
	_counted[key] = true
	var shooter := int(shot.get("shooter", -1))
	var victim_lane := int(shot.get("target", -1))
	if victim_lane == RailsPath.LANE_A:
		deaths += 1
		run.lose_life()
		var who := sim.rules.bot_key_for(shooter) if sim.rules != null else ""
		print("[road] death · lives %d · by %s" % [run.lives, who])
		if run.is_out_of_lives() and not _falling:
			_falling = true
			_felled_by = Roster.base_of(who) if Roster.is_key(who) else ""
			_fall_left = FALL_HOLD_SEC
		_save()
		return
	if Hitboxes.lane_of_target(shooter) != RailsPath.LANE_A:
		return
	_style.kills = int(_style.kills) + 1
	var scope := float(shot.get("scope", 0.0))
	var tuning := sim.rifle_tuning
	if scope <= Herald.NO_SCOPE:
		_style.noscopes = int(_style.noscopes) + 1
	elif tuning != null and scope >= tuning.snap_start_seconds() and scope <= tuning.snap_end_seconds():
		_style.quickscopes = int(_style.quickscopes) + 1
	elif int(shot.get("zone", 0)) == Hitboxes.ZONE_HEAD:
		_style.headshots = int(_style.headshots) + 1
	var range_m := float(shot.get("range", 0.0))
	if range_m >= RoadRun.LONG_KILL_M:
		_style.long = int(_style.long) + 1
	var victim := sim.rules.bot_key_for(Hitboxes.target_id(victim_lane, int(shot.get("seat", 0)))) \
		if sim.rules != null else ""
	run.note_kill(range_m, Herald.kill_line(shot, tuning, false, false),
		Roster.base_of(victim) if Roster.is_key(victim) else "")


## What the person's lane carries out of the joust: a living rider's wounds, and the horse's hits
## unless somebody fell from it in the last round (decided at Start M21).
func _carried_out() -> Dictionary:
	var mount := sim.mount_for_lane(RailsPath.LANE_A)
	var out := {RoadRun.PRIMARY: 0, RoadRun.SECOND: 0, "horse": 0}
	if mount == null:
		return out
	var fell := false
	for rider: Rider in mount.seats():
		var key := RoadRun.PRIMARY if rider.seat == Hitboxes.SEAT_PRIMARY else RoadRun.SECOND
		if rider.is_alive():
			out[key] = mini(rider.wounds(), MatchRules.CARRY_MAX)
		else:
			fell = true
	out["horse"] = 0 if fell else mini(mount.horse_hits(), MatchRules.CARRY_MAX)
	return out


## A joust ended: record it and save, before the Reckoning is up.
func _on_match_ended(winner_lane: int, wins: Dictionary) -> void:
	if not active or phase != Phase.RIDING:
		return
	_fall_left = -1.0
	var stop := run.here_stop()
	var won := winner_lane == RailsPath.LANE_A
	var score := [int(wins.get(RailsPath.LANE_A, 0)), int(wins.get(RailsPath.LANE_B, 0))]
	var earned := run.record_joust(won, score, _carried_out(), _style)
	print("[road] result %s · %s %d-%d · renown +%d = %d · carries %s · lives %d" % [
		stop.key if stop != null else "?", "won" if won else "lost", score[0], score[1], earned,
		run.renown, JSON.stringify({"wounds": run.wounds, "horse": run.horse}), run.lives])
	if not won and _felled_by == "":
		var ids := run.opponents(stop.key) if stop != null else []
		_felled_by = Roster.base_of(String(ids[0])) if not ids.is_empty() else ""
	phase = Phase.RESULTS
	_save()
	changed.emit()
	if _auto:
		_auto_onward()


func _auto_onward() -> void:
	while is_inside_tree() and (screen.results_page == null or not is_instance_valid(screen.results_page)):
		await get_tree().process_frame
		if phase != Phase.RESULTS:
			return
	await get_tree().create_timer(AUTO_READ_SEC).timeout
	if phase == Phase.RESULTS and screen.results_page != null and is_instance_valid(screen.results_page):
		screen.results_page.press_onward()


## The results page's way on (docs/UI_FLOW.md §4.12, "After a joust").
func onward_label() -> PackedStringArray:
	return Lines.label("road_onward")


func after_results() -> void:
	if not active:
		return
	if run.is_out_of_lives():
		_fallen()
		return
	var last: Dictionary = run.log[run.log.size() - 1] if not run.log.is_empty() else {}
	if bool(last.get("won", false)):
		run.advance()
		_save()
		_after_stop()
	else:
		_open_choice()


## After a lost joust: REMATCH, or RIDE PAST and give it up (not at a gate).
func _open_choice() -> void:
	phase = Phase.CHOICE
	var page := RoadChoicePage.new()
	page.run = run
	page.people = people_names()
	page.on_rematch = func() -> void:
		run.rematch()
		_save()
		var stop := run.here_stop()
		print("[road] rematch %s (%d)" % [stop.key, run.rematches])
		_prepare(stop)
		_ride_out()
	page.on_ride_past = func() -> void:
		run.ride_past()
		if not run.rival.is_empty():
			print("[road] rival %s waits at stretch %d" % [run.rival.id, int(run.rival.stretch) + 1])
		_save()
		_after_stop()
	_push(page)


## The pause menu's YIELD: lose the joust and spend a life, then ride past - or, at a gate, ride it
## again (decided at Start M21).
func yield_joust() -> void:
	if not active or phase != Phase.RIDING:
		return
	_act_left = -1.0
	if grounds != null and grounds.has_method(&"close_pause"):
		grounds.call(&"close_pause")
	var stop := run.here_stop()
	run.lose_life()
	var wins := sim.round_wins
	var score := [int(wins.get(RailsPath.LANE_A, 0)), stop.wins if stop != null else 1]
	run.record_joust(false, score, _carried_out(), _style, true)
	print("[road] yields %s · lives %d" % [stop.key if stop != null else "?", run.lives])
	sim.hold_start = true
	sim.restart_match()
	_save()
	if run.is_out_of_lives():
		var ids := run.opponents(stop.key) if stop != null else []
		_felled_by = Roster.base_of(String(ids[0])) if not ids.is_empty() else ""
		_fallen()
	elif run.may_ride_past():
		run.ride_past()
		_save()
		_after_stop()
	else:
		run.rematch()
		_prepare(stop)
		_ride_out()


## The last life went mid-joust: the joust ends here.
func _stop_fallen() -> void:
	_fall_left = -1.0
	var stop := run.here_stop()
	var wins := sim.round_wins
	var score := [int(wins.get(RailsPath.LANE_A, 0)), int(wins.get(RailsPath.LANE_B, 0))]
	run.record_joust(false, score, _carried_out(), _style)
	sim.hold_start = true
	sim.restart_match()
	print("[road] out of lives mid-joust at %s" % (stop.key if stop != null else "?"))
	_save()
	_fallen()


## FALLEN: back to the last town if a fall-back is left, else the end.
func _fallen() -> void:
	phase = Phase.FALLEN
	print("[road] fallen · by %s · fall-backs %d · %s" % [_felled_by, run.fallbacks,
		"falls back" if run.can_fall_back() else "the end"])
	var page := RoadFallenPage.new()
	page.run = run
	page.people = people_names()
	page.felled_by = _felled_by
	page.on_next = func() -> void:
		if run.can_fall_back():
			run.fall_back()
			print("[road] fell back to %s · checkpoint %s · %s" % [run.current().town,
				run.state_digest(), run.describe()])
			_save()
			apply_lineup()
			_open_town(false)
		else:
			run.end("fallen", _felled_by)
			_end()
	_push(page)


# --- Between stops ---

## The ride (docs/UI_FLOW.md §4.12): about 5 s alongside your horse cantering off down the road,
## skippable. Client-only, like the ceremony; nothing in the sim rides it. An unattended or headless
## run skips straight on.
func _travel(then: Callable) -> void:
	phase = Phase.TRAVEL
	screen.stack.clear()
	_page = null
	if _auto or not Vista.available() or split == null:
		then.call()
		return
	_ride = RoadRide.new()
	_ride.name = "RoadRide"
	add_child(_ride)
	_ride.finished.connect(func() -> void:
		if _ride != null:
			_ride.queue_free()
			_ride = null
		then.call(), CONNECT_ONE_SHOT)
	_ride.stage(self)
	changed.emit()


func _ceremony_now() -> void:
	screen.stack.clear()
	_page = null
	_ceremony = RoadCeremony.new()
	add_child(_ceremony)
	_ceremony.finished.connect(func() -> void:
		_ceremony.queue_free()
		_ceremony = null
		_open_capital(), CONNECT_ONE_SHOT)
	_ceremony.stage(self)


# --- The end ---

func _end() -> void:
	phase = Phase.END
	_finish_record()
	_save()
	print("[road] the end · %s · %s" % [run.epitaph(), run.describe()])
	var page := RoadEndPage.new()
	page.run = run
	page.people = people_names()
	page.on_next = _spoils
	_push(page, "road_end")


func _spoils() -> void:
	var page := RoadSpoilsPage.new()
	page.run = run
	page.people = people_names()
	page.lines = spoils_lines()
	page.on_next = _leave
	_push(page, "road_end")


## SAVE & QUIT, after a confirm: back to the menus. On resume a joust restarts at 0-0.
func ask_save_and_quit() -> void:
	var confirm := ConfirmPage.new()
	confirm.title = Lines.title("road_save_quit")
	confirm.detail = Lines.line("road", "save_quit_detail")
	confirm.no_text = Lines.line("tourney", "keep_riding", "Keep riding")
	confirm.yes_text = Lines.label("save_quit")[0]
	confirm.confirmed.connect(func() -> void:
		confirm.closed.emit()
		save_and_quit())
	screen.stack.push(confirm)


func save_and_quit() -> void:
	if not active:
		return
	_save()
	print("[road] saved and quit at %s · %s" % [_where(), run.digest()])
	_leave()


## Back to the menus. [param relaunching] (a second player took the seat): to the menus even under
## a harness, which rides the arena again from there.
func _leave(relaunching := false) -> void:
	_restore_seats()
	active = false
	if (pilot != "" or autoride != "") and not relaunching:
		_harness_over()
		return
	MenuMemory.leave_from(PackedStringArray(["ride_alone"]), "LongRoad")
	screen.leave.emit("", PackedStringArray(["ride_alone"]))


func _harness_over() -> void:
	print("[road] over · ridden %d · saves %d · deaths %d · worlds computed %d · eased %d · %s" % [
		ridden, saves, deaths, worlds.computed if worlds != null else -1,
		worlds.eased if worlds != null else -1, run.describe()])
	get_tree().quit()


# --- Who rides ---

func _autoride() -> void:
	for target: int in SeatTable.TARGETS:
		var rider := sim.rider_for_target(target)
		var old := rider.get_node_or_null(^"Autopilot") if rider != null else null
		if old != null:
			rider.remove_child(old)
			old.queue_free()
	for rider: Rider in sim.local_riders:
		for child in rider.get_children():
			if child is LocalPlayer:
				var hands := child as LocalPlayer
				hands.set_process(false)
				if NetworkTime.before_tick_loop.is_connected(hands._sample):
					NetworkTime.before_tick_loop.disconnect(hands._sample)
				if NetworkTime.after_tick_loop.is_connected(hands._shoot):
					NetworkTime.after_tick_loop.disconnect(hands._shoot)
		var driver := BotRider.new()
		driver.name = "Autopilot"
		driver.setup(rider, sim, BotDifficulty.from_key(autoride))
		rider.add_child(driver)


## Seat the people the run has in its chairs: one, or a couch pair, the pair maybe swapped. A benched
## couch player has no chair, and their window gives way.
func apply_lineup() -> void:
	if not NetClock.is_server or sim == null or pilot != "":
		return
	var lineup := run.lineup()
	var order: Array[int] = lineup.duplicate()
	for p in run.profiles.size():
		if not order.has(p):
			order.append(p)
	if store != null:
		for i in order.size():
			if order[i] < run.profiles.size():
				store.set_seat(i, run.profiles[order[i]])
	var names: Array = []
	var titles: Array = []
	for i in order.size():
		names.append(_names[order[i]] if order[i] < _names.size() else "")
		titles.append(_titles[order[i]] if order[i] < _titles.size() else "")
	NetClock.requested_names = names
	NetClock.requested_titles = titles
	if store != null:
		var worn: Array = []
		for i in lineup.size():
			worn.append(store.loadout(i))
		sim.local_loadouts = worn
	if split != null:
		split.set_lineup(lineup)
	sim.seat_locals(run.targets())
	sim.fill_bot_seats()
	if stats != null:
		stats.call(&"_snapshot")
	print("[road] lineup %s · chairs %s" % [str(lineup), str(run.targets())])


func _restore_seats() -> void:
	if store == null or run == null:
		return
	for p in run.profiles.size():
		store.set_seat(p, run.profiles[p])
	NetClock.requested_names = _names.duplicate() if not _names.is_empty() else NetClock.requested_names
	NetClock.requested_titles = _titles.duplicate() if not _titles.is_empty() else NetClock.requested_titles
	store.flush()


# --- The record ---

func _note_entered() -> void:
	if store == null:
		return
	for player in run.profiles.size():
		RoadRecord.note_set_off(_sheet(player), run.road.config.grade)
	store.flush()


## The run is over: into each person's record, once.
func _finish_record() -> void:
	if store == null or run.noted:
		return
	run.noted = true
	for player in run.profiles.size():
		RoadRecord.note_finish(_sheet(player), run.road.config.grade, run.towns_reached,
			run.capital_won, run.renown)
	store.flush()


func _save() -> void:
	if saved == null or store == null:
		return
	saved.put(draft_key(), run)
	saves += 1
	print("[road] saved %s · %s" % [run.digest(), _where()])


## The spoils, as the Reckoning says them.
func spoils_lines() -> PackedStringArray:
	var out := PackedStringArray()
	for player in run.profiles.size():
		var who := String(people_names()[player])
		var sheet := _profile(player).stats if _profile(player) != null else StatSheet.new()
		out.append(Lines.line("road", "renown_line", "%s: %d renown") % [who, run.renown])
		if RoadRecord.best_renown(sheet, run.road.config.grade) == run.renown and run.renown > 0:
			out.append(Lines.line("road", "best_line", "A new best on %s") %
				RoadConfig.grade_name(run.road.config.grade))
		if store != null and _before.has(player):
			for id: StringName in store.earned_by(_profile(player), _before[player] as StatSheet):
				if TitleBook.has(id):
					out.append(Lines.line("results", "earned_title", "%s earned the title %s") % [who,
						TitleBook.text(id)])
				else:
					var camo := CamoLibrary.by_id(id)
					out.append(Lines.line("results", "earned_camo", "%s earned %s") % [who,
						camo.display_name if camo != null else String(id)])
	return out


# --- Names, for the pages and the herald ---

func people_names() -> Array:
	var out := []
	for player in 2:
		var p := _profile(player)
		out.append(p.display_name() if p != null else "Rider %d" % (player + 1))
	return out


func _profile(player: int) -> Profile:
	if store == null or run == null or player >= maxi(run.profiles.size(), run.people()):
		return null
	if player < run.profiles.size():
		var found := store.profile(run.profiles[player])
		if found != null:
			return found
	return store.seated(player)


func draft_key() -> String:
	if not run.profiles.is_empty():
		return run.profiles[0]
	return store.seated(0).id if store != null else ""


func _sheet(player: int) -> StatSheet:
	var p := _profile(player)
	return store.sheet_for(p.id) if p != null else StatSheet.new()


func _where() -> String:
	return "stretch %d step %d%s" % [run.stretch + 1, run.step + 1,
		" (%s)" % run.here if run.here != "" else ""]


func _options_line() -> String:
	var parts := PackedStringArray()
	for option: Road.Stop in run.options():
		var ids := run.opponents(option.key)
		parts.append("%s %s%s" % [option.key, option.kind, " " + ",".join(PackedStringArray(ids)) \
			if not ids.is_empty() else ""])
	return " | ".join(parts)


## "vs Ser N0sc0pe", or "vs Ser N0sc0pe & Dame Lagspike".
func versus_line() -> String:
	var stop := run.here_stop() if run != null else null
	if stop == null:
		return ""
	var names := PackedStringArray()
	for id: Variant in run.opponents(stop.key):
		var k := Roster.knight(String(id))
		names.append(k.short_name() if k != null else String(id))
	return "vs %s" % " & ".join(names) if not names.is_empty() else ""


## What Discord says (docs/UI_FLOW.md §6): "The Long Road · Day 4 · vs Ser N0sc0pe · Rain, dusk"
## riding, "The Long Road · Day 4, the Moor" on the map.
func match_line() -> String:
	if not active or run == null:
		return ""
	var land := Lines.line("road_lands", String(run.pick_here().near_land()),
		WorldPick.name_of(run.pick_here().near_land()))
	if phase != Phase.RIDING:
		return Lines.line("road", "discord_map", "The Long Road · Day %d, %s") % [run.day(), land]
	var where := sim.world_pick.conditions() if sim != null and sim.world_pick != null else ""
	var line := Lines.line("road", "discord_ride", "The Long Road · Day %d · %s") % [run.day(),
		versus_line()]
	return line + (" · " + where if where != "" else "")
