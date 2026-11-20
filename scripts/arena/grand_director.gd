extends TourneyDirector
class_name GrandDirector
## The GRAND TOURNEY in the arena (M27, docs/DESIGN.md "Online play"): a node at a fixed path in
## every arena, as the [Room] is, because RPCs are addressed by path.
##
## [b]On the server it is a mouthpiece[/b]: [GrandHost] rides the tourney and [method publish]es its
## state - the bracket whole, the match riding or next, the phase, who is still on their way - to
## every client, and once more to anyone who arrives.
##
## [b]On a client it is a mirror[/b] (decided at planning: "Clients get a mirror of the director"):
## it reads the server's [Tourney] back ([method Tourney.from_wire]) and puts the single-player
## tourney's own pages over the arena from it - the bracket between matches, the Reckoning after
## each (the room's), then YOUR ROAD, the ceremony and the spoils. Everyone watches one match at a
## time; the next match's riders press READY on the bracket, and whoever is still unready rides 30 s
## later (settled at Start M27). Knocked out, a person may SPECTATE to the ceremony or LEAVE, and
## keeps their placing either way.
##
## It is a [TourneyDirector] so the ceremony and the pages take it as they take the single-player
## one; nothing of the single-player director's own runs here (its [member TourneyDirector.pending]
## is never set for a Grand Tourney).

## How long the server holds the Reckoning before the bracket comes up (settled at Start M27).
const RESULTS_SEC := 12.0

## The server's word, as it was last said.
var state := {}
## Whether this node is the server's.
var serving := false
## This machine's person, by player index in the draw, or -1 before the first word.
var me := -1
var my_account := ""
var match_id := ""
## When the next match's ready-up runs out, on this machine's clock; 0 for none.
var ready_by_msec := 0
## Names of the people the server is still waiting for.
var waiting := PackedStringArray()
## The local record's view of this tourney: entered, and finished.
var noted_entered := false
var noted_finish := false
## Every digest this client printed, for the checks.
var digests := PackedStringArray()

var _shown_key := ""
var _shown_phase := -1
var _shown_count := -1
var _before_sheet: StatSheet
var _ended_pages := false
var _final_shown := false


func _init() -> void:
	name = "GrandDirector"


## A client's arena: everything is handed in, and nothing happens until the server first speaks.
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
	my_account = String(JoinTicket.peek(NetClock.requested_ticket).get("sub", ""))
	match_id = String(JoinTicket.peek(NetClock.requested_ticket).get("mid", ""))
	if screen != null:
		screen.grand = self
	# Anything the server said before the pages were here.
	if not state.is_empty():
		_apply(state)


# --- The server's side ---

## The server's director rides the tourney; this says what it says.
func serve() -> void:
	serving = true
	active = true


func publish(p_state: Dictionary) -> void:
	state = p_state
	_rpc_state.rpc(state)


## Once more to a peer that just arrived.
func publish_to(peer: int) -> void:
	if not state.is_empty():
		_rpc_state.rpc_id(peer, state)


@rpc("authority", "call_remote", "reliable")
func _rpc_state(s: Dictionary) -> void:
	state = s
	if sim != null:
		_apply(s)


# --- The client's side ---

func _apply(s: Dictionary) -> void:
	var wire: Variant = s.get("tourney", null)
	if wire is not Dictionary:
		return
	tourney = Tourney.from_wire(wire as Dictionary)
	key = str(s.get("key", ""))
	var next_phase := clampi(int(s.get("phase", Phase.DRAW)), Phase.IDLE, Phase.END) as Phase
	var left := int(s.get("ready_left_ms", 0))
	ready_by_msec = Time.get_ticks_msec() + left if left > 0 else 0
	waiting = PackedStringArray()
	var w: Variant = s.get("waiting", [])
	if w is Array:
		for n: Variant in (w as Array).slice(0, TourneyConfig.GRAND_SIZE):
			waiting.append(Room.clean_name(str(n)))
	if not active:
		active = true
		print("[grand] in %s as %s" % [tourney.describe(), my_account])
	me = tourney.player_of(my_account)
	# Built typed: a conditional array literal is untyped, and Array[int] refuses it at run time.
	var mine: Array[int] = []
	if me >= 0:
		mine.append(me)
	lineup = mine
	var digest := tourney.digest()
	if digests.is_empty() or digests[digests.size() - 1] != digest:
		digests.append(digest)
	print("[grand] state %s · %s · %d result(s) · digest %s" % [Phase.keys()[next_phase], key,
		tourney.results.size(), digest])
	phase = next_phase
	if phase == Phase.END:
		# The server going away after this is the end of the evening, not a lost link.
		NetClock.reconnect_armed = false
	_note_entered()
	_note_finish()
	_follow()
	changed.emit()


## The pages follow the server: the bracket between matches, nothing while a match rides (the room
## screen clears it), the end pages at the end.
func _follow() -> void:
	if screen == null:
		return
	match phase:
		Phase.DRAW, Phase.BRACKET:
			var fresh := _shown_phase != phase or _shown_key != key or _shown_count != tourney.results.size()
			if fresh or not (_page is GrandBracketPage and is_instance_valid(_page)):
				_open_bracket(true)
			else:
				(_page as GrandBracketPage).refresh_status()
		Phase.END:
			# The final bracket, then the road, the ceremony and the spoils - once the last Reckoning
			# has been read.
			if not _final_shown and not _ended_pages and not _reading_results():
				_open_bracket(true)
	_shown_phase = phase
	_shown_key = key
	_shown_count = tourney.results.size()


func _reading_results() -> bool:
	return screen.results_page != null and is_instance_valid(screen.results_page)


func _open_bracket(animate := true) -> void:
	if _reading_results():
		# The Reckoning gives way to the bracket when the server moves on (settled at Start M27).
		screen.results_page.queue_free()
		screen.results_page = null
	var page := GrandBracketPage.new()
	page.director = self
	page.tourney = tourney
	page.people = people_names()
	page.profiles = [store.seated(0) if store != null else null]
	page.reveal_from = _shown_results if animate else tourney.results.size()
	page.finished = phase == Phase.END
	page.me = me
	if page.finished:
		_final_shown = true
	_shown_results = tourney.results.size()
	_push(page)
	changed.emit()


## The Reckoning's one way on: the bracket now, rather than when the server moves.
func after_results() -> void:
	if not active:
		return
	if phase == Phase.END and _final_shown:
		_end_pages()
	else:
		_open_bracket(true)


func onward_label() -> PackedStringArray:
	return Lines.label("to_bracket")


## The road, the ceremony and the spoils, then The Lists.
func _end_pages() -> void:
	_ended_pages = true
	var page := TourneyRoadPage.new()
	page.tourney = tourney
	page.people = people_names()
	page.only = me
	page.on_next = _ceremony_now
	page.crumbs = PackedStringArray(["Online", "Grand Tourney", "Your road"])
	_push(page)


func _spoils() -> void:
	if _ceremony != null:
		_ceremony.queue_free()
		_ceremony = null
	var page := TourneySpoilsPage.new()
	page.tourney = tourney
	page.lines = spoils_lines()
	page.on_next = leave_tourney
	page.crumbs = PackedStringArray(["Online", "Grand Tourney", "The spoils"])
	_push(page)


func _push(page: MenuPage) -> void:
	screen.stack.clear()
	_page = page
	page.discord = Lines.line("discord", "grand_page", "Reading the Grand Tourney's bracket")
	screen.stack.push(page)


## LEAVE: back to The Lists. A person still in has a knight ride their place once the server has held
## it 60 s; one who is out keeps their placing either way (decided at planning).
func leave_tourney() -> void:
	print("[grand] leaving · %s" % (tourney.placing_text_of_player(me) if tourney != null and me >= 0 else "?"))
	active = false
	MenuMemory.leave_from(PackedStringArray(["lists"]), "Grand")
	screen.leave.emit("", PackedStringArray(["lists", "grand"]))


## Whether this machine's person rides the match set up now.
func riding_next() -> bool:
	return me >= 0 and key != "" and tourney != null and tourney.lineup_for(key).has(me)


## Whether this machine's person is out of it: knocked out, or a knight took their place.
func out() -> bool:
	return tourney == null or me < 0 or tourney.is_finished(me)


## Seconds left to ready up for the next match, or -1.
func ready_left() -> int:
	return maxi(0, ceili((ready_by_msec - Time.get_ticks_msec()) / 1000.0)) if ready_by_msec > 0 else -1


## READY on the bracket: this machine's rider is ready for the next match.
func ready_up() -> void:
	if sim == null:
		return
	for slot in sim.local_riders.size():
		sim.set_local_ready(true, slot)
	print("[grand] ready for %s" % key)


# --- The record ---

func _note_entered() -> void:
	if noted_entered or store == null or me < 0 or match_id == "":
		return
	noted_entered = true
	var sheet := _sheet(0)
	_before_sheet = StatSheet.from_dict(sheet.to_dict())
	if GrandRecord.note_entered(sheet, match_id):
		store.flush()
		print("[grand] entered: %d now" % GrandRecord.entered(sheet))


func _note_finish() -> void:
	if noted_finish or store == null or me < 0 or not tourney.is_finished(me):
		return
	var placing := tourney.placing_of_player(me)
	if placing <= 0:
		return
	noted_finish = true
	var sheet := _sheet(0)
	if GrandRecord.note_finish(sheet, match_id, placing):
		store.flush()
	print("[grand] finished: %s" % tourney.placing_text_of_player(me))


# --- What the pages and the ceremony ask (TourneyDirector's) ---

## Every person's name by player index, as their tickets vouched for them.
func people_names() -> Array:
	var out := []
	if tourney == null:
		return out
	for player in tourney.config.person_entrants():
		var e := tourney.entrant_of(player)
		# Their own name (M28: a 2v2 teammate's, not the team's), also once a knight took their place.
		if tourney.config.is_teams():
			out.append(tourney.person_name(player))
			continue
		if e < 0:
			e = tourney.stood_in_for(player)
			out.append(String(tourney.entrants[e]["for"].get("name", "?")) if e >= 0 else "?")
		else:
			out.append(tourney.name_of(e))
	return out


func profiles() -> Array:
	return [store.seated(0) if store != null else null]


func _profile(_player: int) -> Profile:
	return store.seated(0) if store != null else null


func _sheet(_player: int) -> StatSheet:
	var p := _profile(0)
	return store.sheet_for(p.id) if p != null else StatSheet.new()


## The ceremony's question: is the champion this machine's person?
func is_mine(e: int) -> bool:
	return me >= 0 and tourney != null and e == tourney.entrant_of(me)


## The champion's rider in this arena: the final's lane they rode in.
func rider_of_entrant(e: int) -> Rider:
	if sim == null or tourney == null:
		return null
	var final := Tourney.key_of(tourney.round_count() - 1, 0)
	var sides := tourney.sides_of(final)
	if not sides.has(e):
		return null
	var lane := RailsPath.LANE_A if e == sides[tourney.home_side(final)] else RailsPath.LANE_B
	return sim.rider_for_target(Hitboxes.target_id(lane, Hitboxes.SEAT_PRIMARY))


## The spoils: the placing, the Grand Crown, and what the record earned this tourney.
func spoils_lines() -> PackedStringArray:
	var out := PackedStringArray()
	if tourney == null or me < 0:
		return out
	var who := String(people_names()[me]) if me < people_names().size() else "?"
	out.append(Lines.line("tourney", "placed_line", "%s: %s") % [who, tourney.placing_text_of_player(me)])
	if tourney.placing_of_player(me) == 1:
		out.append(Lines.line("grand", "crown_line", "%s takes the Grand Crown") % who)
	var sheet := _sheet(0)
	out.append(Lines.line("grand", "record_line", "Grand Tourneys: %d entered · %d won · best %s") % [
		GrandRecord.entered(sheet), GrandRecord.won(sheet), GrandRecord.placing_text(GrandRecord.best(sheet))])
	if store != null and _before_sheet != null and _profile(0) != null:
		for id: StringName in store.earned_by(_profile(0), _before_sheet):
			if TitleBook.has(id):
				out.append(Lines.line("results", "earned_title", "%s earned the title %s") % [who, TitleBook.text(id)])
			else:
				var camo := CamoLibrary.by_id(id)
				out.append(Lines.line("results", "earned_camo", "%s earned %s") % [who,
					camo.display_name if camo != null else String(id)])
	return out


## What Discord says while a match rides: "Grand Tourney · Semi-final · Rain, dusk", or "Watching
## the Grand Tourney · Final" for anyone not in it. A person is never named.
func match_line() -> String:
	if not active or key == "" or tourney == null:
		return ""
	var where := sim.world_pick.conditions() if sim != null and sim.world_pick != null else ""
	var line := Lines.line("discord", "grand_riding" if riding_next() else "grand_watching",
		"Grand Tourney · %s" if riding_next() else "Watching the Grand Tourney · %s") % tourney.round_name(key)
	return line + (" · " + where if where != "" else "")


# --- Unused here: the single-player director's own ---

func withdraw() -> void:
	leave_tourney()


func yield_match() -> void:
	pass
