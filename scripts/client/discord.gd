extends Node
## Discord Rich Presence (autoload "Discord", v0.13.6): tells the Discord app on this machine
## what the player is doing, so it shows on their profile.
##
## Ported from nOSS (game/app/discord.gd, its D186), and the same three rules hold:
## [br]- [b]Presence only.[/b] The SDK's Connect() is never called, so there is no Discord login,
## no token and no account handling: the Discord app already running here knows who the user is
## and publishes what it is handed.
## [br]- [b]Optional all the way down.[/b] The native half is [code]QsjDiscord[/code] in
## [code]native/[/code], which loads Discord's library at runtime. This script never names that
## class - every call goes through [method ClassDB.class_call_static] - so it parses, and the game
## runs, in a checkout where the extension was never built, or where Discord's library is absent.
## [br]- [b]Read off the scene, not reported to.[/b] No game script knows this exists. It looks
## at the current scene every couple of seconds and describes what it finds.
##
## It shows the screen, or in a match the mode, team size, round and score, how many people are
## in it and how long it has run. Never an address, a peer's name or a camo.
##
## There is no in-game switch (the user's call at v0.13.6). It is off for a headless run, for a
## harness scene, and with [code]--no-discord[/code]; closing Discord turns it off for real.
## [code]--discord-log[/code] prints every status as it is sent, the way --audio-log prints cues.

## The Quickscope Jousting application in the Discord Developer Portal. Public by design, not a
## secret. (The portal's public key is for verifying webhooks, which presence never receives.)
const APP_ID := 1570486206884483202
## The art asset uploaded in the portal (Rich Presence -> Art Assets), from
## resources/branding/logo.png.
const LOGO := "logo"
const TITLE := "Quickscope Jousting"
## Discord rate-limits presence updates, and nothing here changes faster than this.
const PUSH_INTERVAL := 2.0
## The native class, by name only. See the class comment for why.
const NATIVE := &"QsjDiscord"

## What fills an empty chair, as the status says it. Keyed by [member MatchRules.bot_key].
const BOT_NAMES := {
	"dummy": "Dummies", "mobile": "Moving targets", "page": "Page bots", "squire": "Squire bots",
	"hedge_knight": "Hedge Knight bots", "knight": "Knight bots", "banneret": "Banneret bots",
	"champion": "Champion bots",
}

var _running := false
## When the game started and when the current match did. The timer counts from the match while
## riding, and from the launch everywhere else, so it never flickers on a menu.
var _launched := 0
var _match_start := 0
## The arena the match timer belongs to, so a new arena restarts it.
var _match_id := 0
## The last activity pushed, so an unchanged one is not sent again.
var _pushed := {}
var _since_push := PUSH_INTERVAL # push the first one straight away
## Whether Discord's first answer has been logged yet.
var _answered := false
## --discord-log: print each status as it is sent.
var _log := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_launched = int(Time.get_unix_time_from_system())
	_log = "--discord-log" in OS.get_cmdline_user_args()
	# No player to speak for on a headless run, and none asked for with --no-discord.
	if DisplayServer.get_name() == "headless" or "--no-discord" in OS.get_cmdline_user_args():
		return
	if not ClassDB.class_exists(NATIVE):
		print("Discord status off: the native extension is not built (tools/setup_native.sh)")
		return
	_running = bool(ClassDB.class_call_static(NATIVE, &"start", APP_ID))
	if _running:
		print("Discord status: %s" % String(ClassDB.class_call_static(NATIVE, &"library_path")).get_file())
	else:
		print("Discord status off: %s" % ClassDB.class_call_static(NATIVE, &"get_error"))


func _exit_tree() -> void:
	if _running:
		ClassDB.class_call_static(NATIVE, &"stop")
		_running = false


func _process(delta: float) -> void:
	if not _running:
		return
	ClassDB.class_call_static(NATIVE, &"poll")
	_log_first_answer()
	_since_push += delta
	if _since_push < PUSH_INTERVAL:
		return
	_since_push = 0.0
	var activity := _describe()
	if activity == _pushed:
		return
	_pushed = activity
	if _log:
		print("Discord status sent: %s" % (_summary(activity) if activity else "(cleared)"))
	if activity.is_empty():
		ClassDB.class_call_static(NATIVE, &"clear_presence")
	else:
		ClassDB.class_call_static(NATIVE, &"set_presence", activity)


## One line in the log the first time Discord answers, which is how a run can tell "the library
## loaded" apart from "Discord actually took it".
func _log_first_answer() -> void:
	if _answered:
		return
	var result := String(ClassDB.class_call_static(NATIVE, &"last_result"))
	if result.is_empty():
		return
	_answered = true
	if result == "ok":
		print("Discord status: shown")
	else:
		print("Discord status: not shown (%s)" % result)


## The two lines and the party as one log line, without the constant image fields.
static func _summary(activity: Dictionary) -> String:
	var line := String(activity.get("details", ""))
	if activity.has("state"):
		line += " | " + String(activity["state"])
	if activity.has("party_size"):
		line += " | %d of %d" % [activity["party_size"], activity["party_max"]]
	return line


## What to show, read off the current scene. {} for a scene that is neither the boot screen nor
## an arena - a harness or tool scene - which takes the status down rather than lying.
func _describe() -> Dictionary:
	var scene := get_tree().current_scene
	var activity := {"large_image": LOGO, "large_text": TITLE, "start_unix": _launched}
	if scene is Boot:
		# The page on top of the menus (M14, docs/UI_FLOW.md §6): "In the main menu", "Picking a
		# duel", "Tinkering". The attract joust behind them is a MatchSim too, but under Boot
		# rather than at the top of the scene, so it never reads as a match.
		_match_id = 0
		activity["details"] = (scene as Boot).menu_line()
		return activity
	# A page over the arena (M15): the lobby room, the results, the chat. "In the lobby (3/4)" - a
	# count, never a name or an address.
	if scene is TournamentGrounds and (scene as TournamentGrounds).menu_line() != "":
		activity["details"] = (scene as TournamentGrounds).menu_line()
		return activity
	var sim: MatchSim = null
	if scene:
		sim = scene.get_node_or_null("MatchSim") as MatchSim
	if sim == null:
		_match_id = 0
		return {}
	if sim.get_instance_id() != _match_id:
		_match_id = sim.get_instance_id()
		_match_start = int(Time.get_unix_time_from_system())
		# A rematch in the same arena is a new match, so its timer starts again too.
		sim.match_reset.connect(func() -> void:
			_match_start = int(Time.get_unix_time_from_system()))
	activity["start_unix"] = _match_start
	# All the reading of the match lives here, so the helpers below stay pure and testable.
	var online := not NetClock.is_solo()
	var kind := "practice" if NetClock.requested_practice else \
		"online" if online or sim.local_players < 2 else "splitscreen"
	if NetClock.requested_mode == "duel":
		kind = "duel"
	var bots := "" if sim.bot_seats().is_empty() else String(BOT_NAMES.get(sim.rules.bot_key, "Bots"))
	# A knight may be named (M19): the 128 are characters shipped with the game, not people.
	var across := _knights_across(sim)
	if not across.is_empty():
		bots = versus(across)
	activity["details"] = _mode_line(kind, sim.rules.team_size, bots,
		sim.world_pick.conditions() if sim.world_pick != null else "")
	# A matchmade match (M26, settled at Start M26): "Ranked Joust · Knight II · Rain, dusk". The
	# opponent is a person, so never named.
	if Online.riding != "":
		activity["details"] = Online.match_line(sim.world_pick.conditions() if sim.world_pick != null else "")
	# A tourney match says its round and who is across (M20, docs/UI_FLOW.md §6): "Tourney 1v1 ·
	# Semi-final vs Ser N0sc0pe · Rain, dusk". The score line under it is the match's, as ever.
	if scene is TournamentGrounds and (scene as TournamentGrounds).director() != null \
			and (scene as TournamentGrounds).director().active:
		var line := (scene as TournamentGrounds).director().match_line()
		if line != "":
			activity["details"] = line
	# The Grand Tourney (M27): "Grand Tourney · Semi-final · Rain, dusk", or "Watching the Grand
	# Tourney · Final". A person is never named.
	if scene is TournamentGrounds and (scene as TournamentGrounds).grand_director() != null \
			and (scene as TournamentGrounds).grand_director().active:
		var grand_line := (scene as TournamentGrounds).grand_director().match_line()
		if grand_line != "":
			activity["details"] = grand_line
	# The Long Road (M21): "The Long Road · Day 4 · vs Ser N0sc0pe · Rain, dusk".
	if scene is TournamentGrounds and (scene as TournamentGrounds).road_director() != null \
			and (scene as TournamentGrounds).road_director().active:
		var road_line := (scene as TournamentGrounds).road_director().match_line()
		if road_line != "":
			activity["details"] = road_line
	var lane := RailsPath.LANE_A
	var seated := is_instance_valid(sim.local_rider)
	if seated:
		lane = sim.local_rider.lane
	activity["state"] = _score_line(sim.phase(), sim.round_number,
		int(sim.round_wins.get(lane, 0)), int(sim.round_wins.get(RailsPath.opposing_lane(lane), 0)),
		sim.match_over(), seated, sim.match_winner() == lane)
	var humans := 0
	for peer: Variant in sim.seats.peers.values():
		if int(peer) > 0:
			humans += 1
	activity.merge(_party(online, humans, 2 * sim.rules.team_size))
	return activity


## The knights riding against this machine's first rider (M19), by short name.
static func _knights_across(sim: MatchSim) -> PackedStringArray:
	var out := PackedStringArray()
	var mine := sim.local_rider.lane if is_instance_valid(sim.local_rider) else -1
	for target: int in SeatTable.TARGETS:
		if sim.seats.peer_of(target) != MatchSim.BOT_PEER_ID or Hitboxes.lane_of_target(target) == mine:
			continue
		var k := sim.rules.knight_for(target)
		if k != null:
			out.append(k.short_name())
	return out


## "vs Ser N0sc0pe", or "vs 2 knights".
static func versus(names: PackedStringArray) -> String:
	if names.size() == 1:
		return "vs %s" % names[0]
	return "vs %d knights" % names.size()


## "Online 2v2", "Splitscreen 1v1", "Practice 1v1 · Knight bots · Storm, night". [param kind] is
## practice, online or splitscreen; [param bots] names what fills the empty chairs, or is empty for
## none; [param conditions] is the weather and the time (M18), or empty before the world is known.
static func _mode_line(kind: String, team_size: int, bots: String, conditions := "") -> String:
	var line := "%s %dv%d" % [kind.capitalize(), team_size, team_size]
	if bots:
		# "Duel 1v1 vs Ser N0sc0pe" (M19) reads as one phrase; "Practice 1v1 · Knight bots" as two.
		line = "%s %s" % [line, bots] if bots.begins_with("vs ") else "%s · %s" % [line, bots]
	return "%s · %s" % [line, conditions] if conditions else line


## The second line: "Forming up", "Round 3 · 2–1", "Won 3–1". The score is always this player's
## side first; with nobody seated at this machine it is lane A's, and the end says who took it
## rather than claiming a win or a loss for nobody.
static func _score_line(phase: int, round_number: int, ours: int, theirs: int,
		over: bool, seated: bool, won: bool) -> String:
	var score := "%d–%d" % [ours, theirs]
	if over or phase == RoundFlow.PHASE_MATCH_END:
		if not seated:
			return "Match over · %s" % score
		return ("Won %s" if won else "Lost %s") % score
	if phase == RoundFlow.PHASE_FORMING:
		return "Forming up"
	return "Round %d · %s" % [round_number, score]


## Party size, or {} for one player alone (Discord would show a pointless "1 of 2"). The id
## groups the party on Discord's side; it only has to match for everyone in it.
static func _party(online: bool, humans: int, seats: int) -> Dictionary:
	if humans < 2 or seats < 2:
		return {}
	return {"party_id": "qsj-online" if online else "qsj-local",
		"party_size": humans, "party_max": maxi(seats, humans)}
