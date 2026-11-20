extends CanvasLayer
class_name RoomScreen
## Everything the lobby room puts over the arena (M15, docs/UI_FLOW.md §4.8-§4.9): the Pavilion
## page while the doors are open, the results when a match ends, the chat feed while one rides, a
## spectator's camera and banner, and the menu music under the room.
##
## [b]The arena keeps the session; this keeps the pages.[/b] [TournamentGrounds] owns the sim, the
## views and the way out, and hears from here only what it has to act on: a page is covering the
## arena (so the hands come off the controls), somebody asked to leave and with what to say on the
## way out, or a Duel's player wants one more.
##
## [b]The results wait for the killcam.[/b] The last kill of a match is the one most worth seeing
## again, so a results page that arrives while it is playing is held until it ends - and the room
## page, which would cover it just the same, waits with it.

## Somebody wants out. [param note] is said on the page they land on; [param route] is where, or
## empty for wherever the session was launched from.
signal leave(note: String, route: PackedStringArray)
## A page went up over the arena, or the last one came down.
signal covering_changed(covering: bool)
## A Duel's or a practice's player wants the same again.
signal ride_again()

## Under the pause menu (PauseMenu.LAYER), over the HUD.
const LAYER := 9
## A [signal leave] route meaning the main menu itself, rather than where the ride was picked.
const TO_MAIN := "main"

var room: Room
var sim: MatchSim
var split: SplitscreenManager
var killcam: Killcam
var mixer: AudioMixer
var stack: MenuStack
var feed: ChatFeed
var music: MenuMusic
var page: RoomPage
var results_page: ResultsPage
## What this machine's players earned this match, as lines for the results page (M16). The arena
## sets it; it is asked when the page is built, after the match's record is in the save.
var spoils := Callable()
## The tourney being ridden, or null (M20): its results page has one way on, to the bracket.
var tourney: TourneyDirector
## The Long Road being ridden, or null (M21): its results page has one way on, as the tourney's.
var road: RoadDirector
## The Grand Tourney's mirror (M27): while it is active there is no Pavilion between matches - the
## bracket is - and the Reckoning's one way on is to it.
var grand: GrandDirector
## Whether this machine is watching rather than riding.
var spectating := false
## Nothing of the room's on screen (M20): the ceremony owns it.
var quiet := false
## The chair being ridden along with, or -1 for the cinematic camera.
var riding_along := -1

var _root: Control
var _covering := false
var _waiting := {}
var _banner: Label


func _init() -> void:
	name = "RoomScreen"
	layer = LAYER


func setup(p_sim: MatchSim, p_room: Room, p_split: SplitscreenManager, p_killcam: Killcam,
		p_mixer: AudioMixer) -> void:
	sim = p_sim
	room = p_room
	split = p_split
	killcam = p_killcam
	mixer = p_mixer
	_root = Control.new()
	_root.name = "Screen"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = UiKit.theme()
	_root.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(_root)
	stack = MenuStack.new()
	_root.add_child(stack)
	stack.sound.use(mixer)
	stack.top_changed.connect(func(_p: Control) -> void: _covered())
	stack.emptied.connect(_covered)
	_banner = UiKit.label("", &"Heading")
	_banner.name = "Spectating"
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_banner.offset_top = UiKit.px(96)
	_banner.add_theme_constant_override(&"outline_size", 6)
	_banner.add_theme_color_override(&"font_outline_color", Color(0, 0, 0, 0.9))
	_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_banner.visible = false
	_root.add_child(_banner)
	feed = ChatFeed.new(room)
	add_child(feed)
	music = MenuMusic.new()
	music.dry = NetClock.requested_audio_log or not AudioMixer.available()
	add_child(music)
	room.changed.connect(_sync)
	room.results_ready.connect(_on_results)
	room.kicked.connect(func(barred: bool) -> void:
		leave.emit(Lines.line("misc", "barred" if barred else "kicked"),
			PackedStringArray(["lists", "open_field", "join"])))
	room.closed.connect(func(_reason: String) -> void:
		leave.emit(Lines.line("misc", "host_fled"), PackedStringArray()))
	# A dedicated server's last word (M24): the match is void, or this ticket was turned away. Said on
	# The Lists, where the matchmade modes live.
	room.noticed.connect(func(line: String) -> void: leave.emit(line, PackedStringArray(["lists"])))
	room.refused.connect(func(line: String) -> void: leave.emit(line, PackedStringArray(["lists"])))
	_sync()


## Whether a page is over the arena now.
func is_covering() -> bool:
	return _covering


## What Discord says while a page is up here (docs/UI_FLOW.md §6), or empty for the match's line.
func menu_line() -> String:
	var top := stack.top() as MenuPage if stack != null else null
	if top == null:
		return ""
	if top is RoomPage:
		return room.lobby_line()
	return top.discord if top.discord != "" else room.lobby_line()


# --- The room ---

func _sync() -> void:
	if not room.active:
		return
	if split != null:
		for view: PlayerView in split.views():
			view.hud().in_room = true
	match room.phase:
		Room.Phase.OPEN, Room.Phase.COUNTDOWN:
			if _waiting.is_empty() and not _grand_on():
				_show_room()
		Room.Phase.RIDING:
			if stack.depth() > 0:
				stack.clear()
			page = null
			results_page = null
			music.stop()
	_covered()


func _grand_on() -> bool:
	return grand != null and grand.active


func _show_room() -> void:
	if (page != null and is_instance_valid(page)) or _grand_on():
		return
	page = RoomPage.new()
	page.room = room
	page.sim = sim
	page.title = Lines.title("room")
	page.crumbs = _crumbs()
	page.discord = Lines.discord("room")
	page.leave_requested.connect(func() -> void: leave.emit("", PackedStringArray()))
	page.readied.connect(func() -> void: music.drop())
	page.closed.connect(func() -> void: page = null)
	stack.push(page)
	music.start()


func _crumbs() -> PackedStringArray:
	if room.matchmade and room.mode == "grand":
		return PackedStringArray(["Online", "Grand Tourney"])
	if room.matchmade:
		return PackedStringArray(["Online", room.mode.capitalize() if room.mode != "" else "Joust", "Pavilion"])
	if room.local:
		return PackedStringArray(["Multiplayer", "Local", "Pavilion"])
	return PackedStringArray(["Multiplayer", "Private", "Pavilion"])


# --- The results ---

func _on_results(data: Dictionary) -> void:
	_waiting = data
	if killcam == null or not killcam.is_playing():
		_show_results()


func _show_results() -> void:
	var data := _waiting
	_waiting = {}
	if room.active:
		_show_room()
	results_page = ResultsPage.new()
	results_page.results = data
	results_page.room = room
	results_page.in_room = room.active and not room.matchmade
	results_page.matchmade = room.matchmade
	if spoils.is_valid():
		results_page.spoils = PackedStringArray(spoils.call())
		for line in results_page.spoils:
			print("[results] spoils: %s" % line)
	results_page.may_rematch = NetClock.is_server
	if tourney != null and tourney.active:
		var director := tourney
		results_page.onward_labels = director.onward_label()
		results_page.onward = func() -> void:
			_close_results()
			director.after_results()
	if _grand_on():
		var mirror := grand
		results_page.onward_labels = mirror.onward_label()
		results_page.onward = func() -> void:
			_close_results()
			mirror.after_results()
	if road != null and road.active:
		var on_road := road
		results_page.onward_labels = on_road.onward_label()
		results_page.onward = func() -> void:
			_close_results()
			on_road.after_results()
	results_page.crumbs = PackedStringArray(_crumbs() + PackedStringArray(["Results"])) if room.active \
		else PackedStringArray(["Results"])
	results_page.discord = Lines.discord("results")
	for rider: Rider in sim.local_riders:
		if not results_page.mine.has(rider.lane):
			results_page.mine.append(rider.lane)
	results_page.to_room.connect(_close_results)
	results_page.watch.connect(_close_results)
	results_page.ride_again.connect(func() -> void:
		_close_results()
		ride_again.emit())
	results_page.change_setup.connect(func() -> void: leave.emit("", PackedStringArray()))
	results_page.main_menu.connect(func() -> void: leave.emit("", PackedStringArray([TO_MAIN])))
	# A matchmade match's ways on (M26): the same queues again from their page, or The Lists.
	var mode := room.mode if room.mode != "" else "casual"
	results_page.requeue.connect(func() -> void:
		Online.requeue_after = Online.last_queues if not Online.last_queues.is_empty() else PackedStringArray([mode])
		leave.emit("", PackedStringArray(["lists", mode])))
	results_page.to_lists.connect(func() -> void: leave.emit("", PackedStringArray(["lists"])))
	stack.push(results_page)
	print("[results] %s · %s" % [results_page.title, Room.results_digest(data)])
	if room.matchmade and room.mode == "ranked" and String(data.get("service_match", "")) != "":
		_weigh(results_page, String(data.service_match))


## How the ranked match just ridden moved this player (M26), once the service has the server's result.
func _weigh(page: ResultsPage, match_id: String) -> void:
	var rating := await Online.match_rating(match_id)
	var line := Online.rating_line(rating)
	print("[results] rating: %s" % (line if line != "" else JSON.stringify(rating)))
	if is_instance_valid(page):
		page.show_rating(line)
	# Discord's tier, and the queue page's, follow.
	Online.fetch_me()


func _close_results() -> void:
	if results_page != null and is_instance_valid(results_page):
		stack.close(results_page)
	results_page = null
	room.set_reading(false)


# --- Keeping up ---

func _process(_delta: float) -> void:
	if not _waiting.is_empty() and (killcam == null or not killcam.is_playing()):
		_show_results()
	_spectate()
	_feed_live()


## The feed shows while nothing covers the arena; under a page, the room's own chat log has the
## lines. Updated the moment the phase or the pages change, not a frame later.
func _feed_live() -> void:
	feed.live = room.active and not room.local and not _covering


func _covered() -> void:
	var now := stack.depth() > 0
	if now == _covering:
		return
	_covering = now
	_feed_live()
	covering_changed.emit(now)


# --- Watching (decided at Start M15: the cinematic camera, bumpers ride along) ---

## A machine with nobody in a chair while a match rides is a spectator: a late joiner, a benched
## player, or the third peer in a full command-line duel.
func _spectate() -> void:
	var view := split.views()[0] if split != null and not split.views().is_empty() else null
	var running := sim.flow.phase_at(NetworkTime.tick) != RoundFlow.PHASE_FORMING
	if room.active:
		running = room.phase == Room.Phase.RIDING
	var want := view != null and sim.local_riders.is_empty() and running and NetClock.is_up
	if want != spectating:
		spectating = want
		riding_along = -1
		if want:
			_cinematic(view)
			print("[room] spectating")
	_banner.visible = spectating and not _covering and not quiet
	if _banner.visible:
		var line := Lines.line("misc", "spectating") if room.active else "SPECTATING"
		_banner.text = "%s\n%s" % [line, Lines.line("misc", "ride_along")]


func _cinematic(view: PlayerView) -> void:
	var rig := AttractRig.new()
	rig.name = "SpectatorRig"
	rig.sim = sim
	view.use_rig(rig)


func _unhandled_input(event: InputEvent) -> void:
	if not spectating or _covering:
		return
	var step := 0
	if event.is_action_pressed(&"ui_tab_next"):
		step = 1
	elif event.is_action_pressed(&"ui_tab_prev"):
		step = -1
	elif event.is_action_pressed(&"view_toggle"):
		# A rider's eyes, or the chase camera over its shoulder (M29).
		var view := split.views()[0] if split != null and not split.views().is_empty() else null
		if view != null and view.rig() != null and not (view.rig() is AttractRig):
			get_viewport().set_input_as_handled()
			view.rig().chase = not view.rig().chase
			print("[room] %s" % ("chase camera" if view.rig().chase else "rider's eyes"))
		return
	if step == 0:
		return
	get_viewport().set_input_as_handled()
	ride_along(step)


## Cycle the camera: the cinematic one, then over each occupied chair's shoulder in turn.
func ride_along(step: int) -> void:
	var view := split.views()[0] if split != null and not split.views().is_empty() else null
	if view == null:
		return
	var chairs: Array[int] = []
	for target: int in SeatTable.TARGETS:
		if sim.seats.peer_of(target) != SeatTable.NOBODY:
			chairs.append(target)
	var order: Array[int] = [-1]
	order.append_array(chairs)
	var at := maxi(0, order.find(riding_along))
	riding_along = order[posmod(at + step, order.size())]
	if riding_along < 0:
		_cinematic(view)
		return
	# That rider's eyes, its crosshair and its hands (M29); the chase camera is a
	# toggle away.
	var rig := CameraRig.new()
	rig.name = "RideAlong"
	view.use_rig(rig)
	rig.setup(sim.rider_for_target(riding_along))
	view.scope().setup(rig.rider, rig)
	print("[room] riding along with lane %s %s" % [
		RailsPath.lane_name(Hitboxes.lane_of_target(riding_along)),
		Hitboxes.seat_name(Hitboxes.seat_of_target(riding_along))])
