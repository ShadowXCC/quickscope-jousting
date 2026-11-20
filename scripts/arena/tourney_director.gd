extends Node
class_name TourneyDirector
## Rides a tourney in one arena (M20, docs/DESIGN.md "The director"): a node at a fixed path in
## every arena, like the [Room], dormant unless the session was launched as a tourney.
##
## [b]Between matches it records, rolls, saves, then sets the next match up in the same scene[/b]
## (decided at planning). A match ends; its result goes into the [Tourney], the rest of its round
## is rolled, the record and the draft are written, and once the Reckoning and the bracket have been
## read, the next match's rules and seats are set and the match restarts behind the bracket page -
## with its weather easing in over the same ground ([WorldSwap]), so no second world is computed.
##
## [b]Host-decided[/b]: everything here runs on the host, which in single player is the only peer.
## The rules it publishes are what every peer reads, which is the shape the multiplayer tourney
## will need (docs/DESIGN.md, "The multiplayer tourney").
##
## [b]Who rides is a plan, not a seat request[/b]: [member lineup] is the local players a match
## seats, in the order the sim numbers them. A benched couch player has no chair, earns nothing,
## and watches the rider full screen (decided at planning).

signal changed()

enum Phase { IDLE, DRAW, RIDING, RESULTS, BRACKET, END }

## The tourney the next arena rides, handed over by the menus or the command line.
static var pending: Tourney = null
## Harness only (tools/tourney_check.sh): a tier key whose plain bots ride the people's chairs, so a
## tourney can be ridden to its end with nobody at the keys.
static var pilot := ""
## Harness only: a tier key whose bots ride the people's own chairs. The people stay seated and
## credited - a benched player's record can be checked - but the hands are a bot's, so a match
## ends when a match would, not when an idle rider is finally shot.
static var autoride := ""
## Harness only: WITHDRAW or YIELD a few seconds into match N (1-based), 0 for never.
static var act_withdraw := 0
static var act_yield := 0
## How long an unattended run reads each page before pressing on.
const AUTO_READ_SEC := 1.2
const ACT_AFTER_SEC := 4.0

var active := false
var tourney: Tourney
## The match riding now, or the next one between matches.
var key := ""
var lineup: Array[int] = [0]
var phase := Phase.IDLE
## Matches ridden this session, and saves written: what the check counts.
var ridden := 0
var saves := 0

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
var drafts: TourneyStore

var _auto := false
var _act_left := -1.0
var _act := ""
var _page: MenuPage
var _shown_results := 0
var _ceremony: TourneyCeremony
## Each person's record as this sitting began, so the spoils can say what the tourney earned.
var _before := {}
## The local players' names and titles as the menus handed them over, in player order: a lineup
## puts them in its own.
var _names: Array = []
var _titles: Array = []


func _init() -> void:
	name = "TourneyDirector"


## Wake up for the tourney in [member pending], if there is one. Everything is handed in because the
## arena owns it; nothing here outlives the scene.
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
	tourney = pending
	pending = null
	active = true
	_auto = NetClock.requested_ready
	drafts = TourneyStore.beside(store.path if store != null else LocalProgressionStore.FILE)
	sim.match_ended.connect(_on_match_ended)
	screen.tourney = self
	print("[tourney] %s · digest %s" % [tourney.describe(), tourney.digest()])
	if store != null:
		if tourney.profiles.is_empty():
			for player in tourney.config.people():
				tourney.profiles.append(store.seated(player).id)
		_restore_seats()
		for player in tourney.config.person_entrants():
			_before[player] = StatSheet.from_dict(_profile(player).stats.to_dict())
	_names = NetClock.requested_names.duplicate()
	_titles = NetClock.requested_titles.duplicate()
	key = tourney.next_ride()
	if key == "":
		_end()
		return
	apply_lineup(key)
	_say_match()
	# A tourney the record has already entered is one being resumed: RESUME, or a match withdrawn.
	if tourney.entered:
		print("[tourney] resumed %s at %s" % [tourney.digest(), key])
	else:
		tourney.entered = true
		_note_entered()
		_save()
	if tourney.results.is_empty():
		_open_draw()
	else:
		_open_bracket(false)


## The rules the first match rides under, for whoever launches the arena: the same
## [method Tourney.rules_for], with the harness's pilot in the people's chairs.
static func first_rules(t: Tourney) -> MatchRules:
	var rules := t.rules_for(t.next_ride())
	_pilot_chairs(t, t.next_ride(), rules)
	return rules


static func _pilot_chairs(t: Tourney, match_key: String, rules: MatchRules) -> void:
	if pilot == "" or match_key == "":
		return
	var sides := t.sides_of(match_key)
	var home := t.home_side(match_key)
	for lane: int in [RailsPath.LANE_A, RailsPath.LANE_B]:
		var e: int = sides[home] if lane == RailsPath.LANE_A else sides[1 - home]
		if not t.is_person(e):
			continue
		rules.chair_bots[Hitboxes.target_id(lane, Hitboxes.SEAT_PRIMARY)] = pilot
		if t.config.is_teams() and str(t.entrants[e].get("second", "")) == "couch":
			rules.chair_bots[Hitboxes.target_id(lane, Hitboxes.SEAT_SECOND)] = pilot


func _process(delta: float) -> void:
	if not active or _act_left < 0.0 or phase != Phase.RIDING:
		return
	if sim.flow.phase_at(NetworkTime.tick) == RoundFlow.PHASE_FORMING:
		return
	_act_left -= delta
	if _act_left <= 0.0:
		_act_left = -1.0
		print("[tourney] harness: %s" % _act)
		if _act == "withdraw":
			withdraw()
		else:
			yield_match()


# --- The pages ---

func _open_draw() -> void:
	phase = Phase.DRAW
	var page := TourneyDrawPage.new()
	page.tourney = tourney
	page.people = people_names()
	page.on_ride = _ride
	_push(page)
	changed.emit()


## The bracket, animating in what is new since it was last shown.
func _open_bracket(animate := true) -> void:
	phase = Phase.BRACKET
	var page := TourneyBracketPage.new()
	page.tourney = tourney
	page.people = people_names()
	page.profiles = profiles()
	page.reveal_from = _shown_results if animate else tourney.results.size()
	page.finished = key == ""
	page.on_next = _ride if key != "" else _road
	page.on_withdraw = withdraw
	_shown_results = tourney.results.size()
	_push(page)
	# The next match's sky eases in behind the page (docs/UI_FLOW.md §4.11, "Behind it").
	if key != "":
		_prepare(key)
	changed.emit()


func _push(page: MenuPage) -> void:
	screen.stack.clear()
	_page = page
	page.discord = Lines.line("discord", "tourney_page", "Reading the bracket")
	screen.stack.push(page)
	if _auto:
		_auto_press(page)


## An unattended run reads each page for a moment and presses its main action.
func _auto_press(page: MenuPage) -> void:
	await get_tree().create_timer(AUTO_READ_SEC).timeout
	if is_instance_valid(page) and page.is_inside_tree() and page == _page:
		if page.has_method(&"press_on"):
			page.call(&"press_on")


## The results page's one way on (decided at planning: the Reckoning, then the bracket).
func onward_label() -> PackedStringArray:
	return Lines.label("to_bracket")


func after_results() -> void:
	if not active:
		return
	key = tourney.next_ride()
	_open_bracket(true)


# --- Riding ---

## Set the next match up under the page: its rules, its chairs, its world.
func _prepare(match_key: String) -> void:
	var rules := tourney.rules_for(match_key)
	_pilot_chairs(tourney, match_key, rules)
	sim.hold_start = true
	sim.set_rules(rules)
	apply_lineup(match_key)
	sim.restart_match()
	_say_match()


## RIDE or NEXT MATCH: the pages come down and the people on the line are ready.
func _ride() -> void:
	if key == "":
		return
	screen.stack.clear()
	_page = null
	phase = Phase.RIDING
	ridden += 1
	for slot in sim.local_riders.size():
		sim.set_local_ready(true, slot)
	if autoride != "":
		_autoride()
	# The round was held under the pages; now it forms, once everybody in a chair is ready.
	sim.hold_start = false
	if sim.can_start():
		sim.start_held()
	print("[tourney] riding %s (%s) · %s" % [key, tourney.round_name(key),
		JSON.stringify(sim.world_pick.to_dict() if sim.world_pick != null else {})])
	if act_withdraw == ridden:
		_act = "withdraw"
		_act_left = ACT_AFTER_SEC
	elif act_yield == ridden:
		_act = "yield"
		_act_left = ACT_AFTER_SEC
	changed.emit()


func _say_match() -> void:
	var pick := tourney.pick_for(key)
	print("[tourney] match %s · %s · %s · plan %s" % [key, tourney.round_name(key),
		versus_line(), JSON.stringify(pick.to_dict())])


## A match ended: record it, roll the rest of its round, and save, before the Reckoning is up.
func _on_match_ended(winner_lane: int, wins: Dictionary) -> void:
	if not active or phase != Phase.RIDING or key == "":
		return
	var home := tourney.home_side(key)
	var winner_side := home if winner_lane == RailsPath.LANE_A else 1 - home
	var score := [0, 0]
	score[home] = int(wins.get(RailsPath.LANE_A, 0))
	score[1 - home] = int(wins.get(RailsPath.LANE_B, 0))
	var lines := {}
	for slot in lineup.size():
		var player := lineup[slot]
		var line := {"world": sim.world_pick.conditions() if sim.world_pick != null else ""}
		if slot < sim.local_riders.size():
			var row: Dictionary = room.tally.chairs.get(sim.local_riders[slot].target_id(), {})
			line["kills"] = int(row.get(StatSheet.KILLS, 0))
			line["headshots"] = int(row.get(StatSheet.HEADSHOTS, 0))
			line["noscopes"] = int(row.get(StatSheet.NOSCOPES, 0))
		lines[player] = line
	var played := key
	var rolled := tourney.record_ride(played, winner_side, score, lines)
	print("[tourney] result %s · %d-%d · rolled %d" % [played, score[0], score[1], rolled.size()])
	phase = Phase.RESULTS
	_finish_people()
	_save()
	key = tourney.next_ride()
	changed.emit()
	if _auto:
		_auto_onward()


## An unattended run does not wait on the Reckoning's button either.
func _auto_onward() -> void:
	while is_inside_tree() and (screen.results_page == null or not is_instance_valid(screen.results_page)):
		await get_tree().process_frame
		if phase != Phase.RESULTS:
			return
	await get_tree().create_timer(AUTO_READ_SEC).timeout
	if phase == Phase.RESULTS and screen.results_page != null and is_instance_valid(screen.results_page):
		screen.results_page.press_onward()


## WITHDRAW: back to the menus. The draft is kept and this match restarts at 0-0 on RESUME.
func withdraw() -> void:
	if not active:
		return
	_save()
	print("[tourney] withdrawn at %s · %s" % [key, tourney.digest()])
	_restore_seats()
	_leave()


## YIELD: give up the match being ridden, and with it the tourney (decided at planning).
func yield_match() -> void:
	if not active or key == "":
		return
	var player := lineup[0] if not lineup.is_empty() else 0
	tourney.yield_player(player)
	print("[tourney] %s yields %s" % [people_names()[player] if player < 2 else "?", key])
	_finish_people()
	_save()
	key = tourney.next_ride()
	if grounds != null and grounds.has_method(&"close_pause"):
		grounds.call(&"close_pause")
	if key == "":
		# Nothing left to ride: the riders go back to the line and wait, so the knights do not ride
		# on behind the end pages and end a match nobody is in.
		sim.hold_start = true
		sim.restart_match()
	_open_bracket(true)


# --- The end ---

func _road() -> void:
	phase = Phase.END
	var page := TourneyRoadPage.new()
	page.tourney = tourney
	page.people = people_names()
	page.on_next = _ceremony_now
	_push(page)
	changed.emit()


func _end() -> void:
	_open_bracket(true)


func _ceremony_now() -> void:
	screen.stack.clear()
	_page = null
	_ceremony = TourneyCeremony.new()
	add_child(_ceremony)
	_ceremony.finished.connect(_spoils)
	_ceremony.stage(self)


func _spoils() -> void:
	if _ceremony != null:
		_ceremony.queue_free()
		_ceremony = null
	var page := TourneySpoilsPage.new()
	page.tourney = tourney
	page.lines = spoils_lines()
	page.on_next = _leave
	_push(page)


## Back to the menus, on the Ride Alone page with the Tourney tile focused.
func _leave() -> void:
	_restore_seats()
	active = false
	if (pilot != "" or autoride != "") and _auto:
		# Harness only: an unattended piloted tourney is a measurement, and it is over.
		print("[tourney] over · ridden %d · saves %d · worlds computed %d · eased %d" % [ridden, saves,
			worlds.computed if worlds != null else -1, worlds.eased if worlds != null else -1])
		get_tree().quit()
		return
	MenuMemory.leave_from(PackedStringArray(["ride_alone"]), "Tourney")
	screen.leave.emit("", PackedStringArray(["ride_alone"]))


# --- Who rides ---

## Harness only ([member autoride]): every rider this machine has is driven by a bot, and the
## player's own input is unhooked. Rebuilt every match, because a lineup moves the riders.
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
	print("[tourney] harness: %d rider(s) ridden by %s" % [sim.local_riders.size(), autoride])



## Seat match [param match_key]'s riders (M20, decided at planning): a couch entrant who is not in
## it is benched - no chair, nothing earned, and their window gives way to the rider's. The store's
## seats, the names, the paint and the hands all follow the lineup, so everything that counts by
## local slot counts the right person.
func apply_lineup(match_key: String) -> void:
	lineup = tourney.lineup_for(match_key)
	if pilot != "" or not NetClock.is_server or sim == null:
		return
	var order: Array[int] = lineup.duplicate()
	for p in tourney.profiles.size():
		if not order.has(p):
			order.append(p)
	if store != null:
		for i in order.size():
			if order[i] < tourney.profiles.size():
				store.set_seat(i, tourney.profiles[order[i]])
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
	sim.seat_locals(tourney.targets_for(match_key))
	sim.fill_bot_seats()
	if stats != null:
		stats.call(&"_snapshot")
	print("[tourney] lineup %s · chairs %s" % [str(lineup), str(tourney.targets_for(match_key))])


## Every local seat back on the profile it rode as when the tourney was drawn.
func _restore_seats() -> void:
	if store == null or tourney == null:
		return
	for p in tourney.profiles.size():
		store.set_seat(p, tourney.profiles[p])
	NetClock.requested_names = _names.duplicate() if not _names.is_empty() else NetClock.requested_names
	NetClock.requested_titles = _titles.duplicate() if not _titles.is_empty() else NetClock.requested_titles
	store.flush()


# --- The record ---

func _note_entered() -> void:
	if store == null:
		return
	for player in tourney.config.person_entrants():
		TourneyRecord.note_entered(_sheet(player), tourney.config.size, tourney.config.grade)
	store.flush()


## Everybody whose tourney just ended goes into the record: the placing, a cup if they won, and the
## feats a title is earned for.
func _finish_people() -> void:
	if store == null:
		return
	var wrote := false
	for player in tourney.config.person_entrants():
		if tourney.noted.has(player) or not tourney.is_finished(player):
			continue
		tourney.noted.append(player)
		var e := tourney.entrant_of(player)
		var sheet := _sheet(player)
		var placing := tourney.placing(e)
		TourneyRecord.note_finish(sheet, tourney.config.size, tourney.config.grade, placing)
		var road: Array = tourney.road.get(player, [])
		if not road.is_empty() and not bool(road[0].won) and not bool(road[0].get("yield", false)):
			TourneyRecord.note_feat(sheet, "first_out")
		for line: Dictionary in road:
			var k := tourney.knight_of(int(line.opponent))
			if bool(line.won) and k != null and k.tier == BotDifficulty.Tier.CHAMPION:
				TourneyRecord.note_feat(sheet, "giant")
		print("[tourney] %s finishes: %s" % [people_names()[player], tourney.placing_text(e)])
		wrote = true
	if wrote:
		store.flush()


func _save() -> void:
	if drafts == null or store == null:
		return
	drafts.put(draft_key(), tourney)
	saves += 1
	print("[tourney] saved %s · %d result(s)%s" % [tourney.digest(), tourney.results.size(),
		" · done" if tourney.is_done() else ""])


## The spoils, as the Reckoning says them (docs/UI_FLOW.md §4.11, "the spoils").
func spoils_lines() -> PackedStringArray:
	var out := PackedStringArray()
	for player in tourney.config.person_entrants():
		var who := String(people_names()[player])
		var e := tourney.entrant_of(player)
		out.append(Lines.line("tourney", "placed_line", "%s: %s") % [who, tourney.placing_text(e)])
		if tourney.placing(e) == 1:
			out.append(Lines.line("tourney", "cup_line", "%s takes the cup: %s") % [who,
				TourneyRecord.cup_name(TourneyRecord.key_of(tourney.config.size, tourney.config.grade))])
		var sheet := _profile(player).stats if _profile(player) != null else StatSheet.new()
		var best := TourneyRecord.best(sheet, tourney.config.size, tourney.config.grade)
		if best > 0 and best == tourney.placing(e):
			out.append(Lines.line("tourney", "best_line", "Best at this size and grade: %s") %
				tourney.placing_text(e))
		# Titles and camos earned since this sitting began, said as the Reckoning says them.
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

## Each local player's name as the pages say it: by the profile they were drawn as, whichever
## seat a lineup has them in.
func people_names() -> Array:
	var out := []
	for player in 2:
		var p := _profile(player)
		out.append(p.display_name() if p != null else "Rider %d" % (player + 1))
	return out


func profiles() -> Array:
	return [_profile(0), _profile(1)]


## Player [param player]'s profile: the one the tourney was drawn for, not whoever holds that seat.
## Null for a player who is not here - asking the store for an empty seat would make one.
func _profile(player: int) -> Profile:
	if store == null or tourney == null or player >= tourney.config.people():
		return null
	if player < tourney.profiles.size():
		var found := store.profile(tourney.profiles[player])
		if found != null:
			return found
	return store.seated(player)


## Where the draft is kept: the first profile the tourney was drawn for.
func draft_key() -> String:
	if not tourney.profiles.is_empty():
		return tourney.profiles[0]
	return store.seated(0).id if store != null else ""


func _sheet(player: int) -> StatSheet:
	var p := _profile(player)
	return store.sheet_for(p.id) if p != null else StatSheet.new()


## Whether entrant [param e] is this machine's own, for the ceremony: any person here (M27: the
## Grand Tourney's director says only its own).
func is_mine(e: int) -> bool:
	return tourney != null and tourney.is_person(e)


## The rider of entrant [param e] in this arena, if they are riding in it: what the ceremony sweeps.
func rider_of_entrant(e: int) -> Rider:
	if sim == null or tourney == null:
		return null
	if tourney.is_person(e):
		var player := int(tourney.entrants[e].player)
		var slot := lineup.find(player)
		if slot >= 0 and slot < sim.local_riders.size():
			return sim.local_riders[slot]
		return sim.rider_for_target(Hitboxes.target_id(RailsPath.LANE_A, Hitboxes.SEAT_PRIMARY))
	var k := tourney.knight_of(e)
	if k == null:
		return null
	for target: Variant in sim.rules.chair_bots:
		if String(sim.rules.chair_bots[target]) == k.id:
			return sim.rider_for_target(int(target))
	return null


## "vs Ser N0sc0pe", or "vs Sir Aldric" in a couch duel.
func versus_line() -> String:
	if key == "":
		return ""
	var sides := tourney.sides_of(key)
	var home := tourney.home_side(key)
	return "vs %s" % tourney.name_of(sides[1 - home], people_names())


## What Discord says while a tourney match rides (docs/UI_FLOW.md §6):
## "Tourney 1v1 · Semi-final vs Ser N0sc0pe · Rain, dusk".
func match_line() -> String:
	if not active or key == "":
		return ""
	var where := sim.world_pick.conditions() if sim != null and sim.world_pick != null else ""
	# A knight may be named; a person never is (docs/UI_FLOW.md §6), so a couch duel is "vs the couch".
	var sides := tourney.sides_of(key)
	var across := sides[1 - tourney.home_side(key)]
	var versus := versus_line() if not tourney.is_person(across) \
		else Lines.line("tourney", "vs_couch", "vs the couch")
	var line := "Tourney %dv%d · %s %s" % [tourney.config.teams, tourney.config.teams,
		tourney.round_name(key), versus]
	return line + (" · " + where if where != "" else "")
