extends Node
class_name AudioMixer
## The bus graph and the voices that play through it (M11).
##
## [b]The buses are built in code rather than shipped as a layout resource.[/b]
## There are eleven of them and five are the same bus with a different pan, so
## as a [code].tres[/code] this would be a wall of generated-looking text that
## nobody could review; as a function it is a graph you can read. It also means
## a unit test can assert the graph exists, which a resource would not.
##
## [b]Five pan buses, because Godot pans a voice by its bus.[/b] An
## [AudioStreamPlayer] has no pan of its own - the effect lives on a bus - so a
## continuously panned mix needs a bus per simultaneous voice. Five fixed
## positions cost five buses and are inaudible as quantisation on sounds that
## last a tenth of a second. See [SoundField].
##
## [b]Nothing is played, loaded or even started on a machine with no window.[/b]
## Every harness in [code]tests/net/[/code] runs headless and their timings are
## what the netcode's verification rests on; an audio thread and two dozen
## resource loads on that path is exactly the kind of cosmetic weight M8's note
## warns about. A headless peer makes no sound, so it builds no graph.
##
## [b]And it can be asked what it would have played.[/b] With [member dry] set,
## every cue is printed as a CUE line and no voice is taken - which is how
## tools/pageant_check.sh checks the audio on a machine with no speaker.

const SFX := &"Sfx"
const HERALD := &"Herald"
const AMBIENCE := &"Ambience"
## The menus' loop and the menus' clicks (M14, docs/UI_FLOW.md §2.3, §4.6), each with its own
## slider in the Tinkerer.
const MUSIC := &"Music"
const MENU := &"Menu"
## Every bus the settings give a level to, by the GameSettings field that holds it.
const LEVELS := {SFX: &"sfx_volume", HERALD: &"herald_volume", AMBIENCE: &"ambience_volume",
	MUSIC: &"music_volume", MENU: &"menu_volume"}
## How far the attract joust's world sounds sit under the music, in dB.
const DUCK_DB := -12.0
## One per entry in [constant SoundField.PAN].
const PAN_BUS := "SfxPan%d"

## How many sounds can be in the air at once.
##
## A 2v2 is four riders, two horses and a hit marker; the hooves alone are about
## six voices a second. Twenty-four leaves room for a volley without ever
## stealing a shot, which is the one voice that must never be dropped.
const VOICES := 24

## Print every cue instead of playing it. Set by the checks.
var dry := false
## Every cue this process has raised, newest last, capped at
## [constant REMEMBERED].
##
## [b]Kept whether or not anything is playing, because it is the only way to
## check the audio.[/b] A harness has no ears; what it can do is read back what
## would have been heard and when. tests/net/pageant_check.gd asserts against
## this - that an enemy rifle at 500 m arrives 1.4 seconds late in the far
## recording, that your own does not, that a bot's does not go off at your own
## muzzle. Each entry is a Dictionary: id, delay, gain, pan, distance, bus.
var cues: Array[Dictionary] = []

## How many cues to keep. A long match raises a few thousand hoofbeats and
## nothing is served by keeping all of them.
const REMEMBERED := 2048

var _voices: Array[AudioStreamPlayer] = []
var _pending: Array[Dictionary] = []
var _built := false


## Whether this process can make a sound at all.
static func available() -> bool:
	return DisplayServer.get_name() != "headless"


func _ready() -> void:
	# Last, so a cue raised this frame is heard this frame rather than next.
	process_priority = 400
	# [b]Kept running through a pause, so the menus can be heard (v0.13.3).[/b]
	# An offline pause really does freeze the tree (NetClock.thaw), and a voice
	# under a frozen node does not play - so with the default mode the pause
	# menu made no sound at all, which is the one menu that exists over a
	# running match. PauseMenu itself is PROCESS_MODE_ALWAYS for the same
	# reason. The frozen world does not leak out through this: see _process,
	# which holds every delayed cue until the match is running again.
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not available():
		# A headless peer has nobody to hear it: no buses, no voices, no
		# streams. See the class comment - this is the rule that keeps the net
		# checks' timing the timing they were verified at.
		return
	_build_buses()
	for i in VOICES:
		var voice := AudioStreamPlayer.new()
		voice.name = "Voice%d" % i
		add_child(voice)
		_voices.append(voice)


## Master, three children, and five pans under the first of them.
##
## Built once per process and found by name, because [AudioServer] indices move
## when a bus is added and this node can be created again when the scene
## changes.
func _build_buses() -> void:
	if _built:
		return
	# Each bus by name, so a graph built by an older mixer in this process (the menus' music
	# and menu buses arrived at M14) gains what it lacks rather than being taken as complete.
	for name: StringName in [SFX, HERALD, AMBIENCE, MUSIC, MENU]:
		if AudioServer.get_bus_index(name) < 0:
			_add_bus(name, &"Master")
	for i in SoundField.PAN.size():
		if AudioServer.get_bus_index(StringName(PAN_BUS % i)) >= 0:
			continue
		var index := _add_bus(StringName(PAN_BUS % i), SFX)
		var panner := AudioEffectPanner.new()
		panner.pan = SoundField.PAN[i]
		AudioServer.add_bus_effect(index, panner)
	_built = true
	apply_levels(_levels)


func _add_bus(name: StringName, send: StringName) -> int:
	var index := AudioServer.bus_count
	AudioServer.add_bus(index)
	AudioServer.set_bus_name(index, name)
	AudioServer.set_bus_send(index, send)
	return index


## Play [param id] as [param heard] describes it. Does nothing if it is too
## quiet to be worth a voice.
func play(id: StringName, heard: SoundField.Heard) -> void:
	if not heard.audible:
		return
	_cue(id, heard.gain_db, StringName(PAN_BUS % heard.pan), heard.delay,
		heard.distance, heard.pan)


## Play [param id] flat on [param bus]: the herald, the hit marker, the menus.
## Nothing with a place in the world.
func play_flat(id: StringName, bus: StringName, gain_db: float = 0.0) -> void:
	_cue(id, gain_db, bus, 0.0, -1.0, SoundField.PAN_CENTRE)


## Play [param id] flat on [param bus], [param delay] seconds from now: the crowd's reaction comes
## a beat after what it reacts to (M20).
func play_flat_after(id: StringName, bus: StringName, gain_db: float, delay: float) -> void:
	_cue(id, gain_db, bus, maxf(0.0, delay), -1.0, SoundField.PAN_CENTRE)


## Start [param id] looping on the ambience bus and return its voice.
func loop(id: StringName, gain_db: float = -6.0) -> AudioStreamPlayer:
	if dry or not available():
		_remember({"id": id, "delay": 0.0, "gain": gain_db, "pan": SoundField.PAN_CENTRE,
			"distance": -1.0, "bus": AMBIENCE, "loop": true})
		# Said, as every other cue is (M18): the weather's beds are checked off this line.
		if dry:
			print("CUE %s loop %+.1fdB bus=%s" % [id, gain_db, AMBIENCE])
		return null
	var stream := SoundBank.stream(id)
	if stream == null:
		return null
	var voice := AudioStreamPlayer.new()
	voice.name = "Loop_%s" % id
	voice.stream = stream
	voice.bus = AMBIENCE
	voice.volume_db = gain_db
	add_child(voice)
	voice.play()
	return voice


func _cue(id: StringName, gain_db: float, bus: StringName, delay: float,
		distance: float, pan: int) -> void:
	_remember({"id": id, "delay": delay, "gain": gain_db, "pan": pan,
		"distance": distance, "bus": bus, "loop": false})
	if dry:
		print("CUE %s %s bus=%s" % [id,
			("flat" if distance < 0.0 else "%.0fm %+.1fdB pan %+.1f after %.0fms" % [
				distance, gain_db, SoundField.PAN[pan], delay * 1000.0]), bus])
		return
	if not available():
		return
	if delay <= 0.001:
		_start(id, gain_db, bus)
		return
	# [b]Delayed by holding the voice back, not by an effect.[/b] The delay is
	# the time the sound spends in the air, up to a second and a half across a
	# 500 m pass, and a delay effect on a bus would smear every other sound
	# through it. Holding the start is exact and costs one entry in a list.
	_pending.append({"id": id, "gain": gain_db, "bus": bus, "left": delay})


func _remember(cue: Dictionary) -> void:
	cues.append(cue)
	if cues.size() > REMEMBERED:
		cues = cues.slice(cues.size() - REMEMBERED)


## Every cue raised for [param id].
func cues_for(id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for cue in cues:
		if cue.get("id", &"") == id:
			out.append(cue)
	return out


func _process(delta: float) -> void:
	if _pending.is_empty():
		return
	# [b]A sound still in the air belongs to the match, so it waits with it.[/b]
	# This node goes on processing through a pause so that a menu can click, but
	# a rifle report crossing 400 m of lists is the world talking - maturing it
	# over a frozen arena would be a crack from a horse that is not moving, and
	# the delay it is counting down is distance rather than wall-clock time.
	if get_tree().paused:
		return
	var still: Array[Dictionary] = []
	for cue in _pending:
		cue["left"] = (cue["left"] as float) - delta
		if (cue["left"] as float) > 0.0:
			still.append(cue)
			continue
		_start(cue["id"] as StringName, cue["gain"] as float, cue["bus"] as StringName)
	_pending = still


func _start(id: StringName, gain_db: float, bus: StringName) -> void:
	var stream := SoundBank.stream(id)
	if stream == null:
		return
	var voice := _free_voice()
	if voice == null:
		return
	voice.stream = stream
	voice.bus = bus
	voice.volume_db = gain_db
	voice.play()


## A voice that is not busy, or null when every one of them is.
##
## [b]Nothing is stolen.[/b] Cutting a sound off mid-way to start another is
## audible and the thing most likely to be cut is the longest - which here is the
## far rifle, the one cue a player most needs. Dropping the new sound instead
## costs a hoofbeat nobody will miss.
func _free_voice() -> AudioStreamPlayer:
	for voice in _voices:
		if not voice.playing:
			return voice
	return null


## Set the whole mix's level, 0 to 1. Called from the command line (--volume),
## from the pause menu's slider, and from [Boot] at startup for whatever the
## settings file holds.
##
## [b]Static, because it writes the process-wide Master bus and nothing on this
## node (v0.13.1).[/b] That is also what makes it survive a scene change on its
## own: the title screen has no mixer to ask, and the arena's mixer is built
## and freed with the match.
static func set_level(linear: float) -> void:
	var master := AudioServer.get_bus_index(&"Master")
	if master < 0:
		return
	AudioServer.set_bus_mute(master, linear <= 0.0001)
	AudioServer.set_bus_volume_db(master, linear_to_db(clampf(linear, 0.0001, 1.0)))


## The settings the buses were last levelled from, so a mixer built later levels its own.
static var _levels: GameSettings = null
static var _ducked := false


## Level every bus from `settings` (M14): Master, then each of [constant LEVELS]. Static for
## the reason [method set_level] is - the buses outlive any one mixer - and remembered, so a
## mixer that builds the graph afterwards levels it the same way. The Master level is left to
## [method set_level] when `master` is false, which is how --volume keeps winning.
static func apply_levels(settings: GameSettings, master := true) -> void:
	if settings == null:
		return
	_levels = settings
	if master:
		set_level(settings.master_volume)
	for bus: StringName in LEVELS:
		_level_bus(bus, float(settings.get(LEVELS[bus])))


static func _level_bus(bus: StringName, linear: float) -> void:
	var index := AudioServer.get_bus_index(bus)
	if index < 0:
		return
	var db := linear_to_db(clampf(linear, 0.0001, 1.0))
	if _ducked and (bus == SFX or bus == AMBIENCE):
		db += DUCK_DB
	AudioServer.set_bus_mute(index, linear <= 0.0001)
	AudioServer.set_bus_volume_db(index, db)


## Put the world's sounds under the music (the attract joust), or take them back out.
static func duck(on: bool) -> void:
	_ducked = on
	if _levels != null:
		for bus: StringName in [SFX, AMBIENCE]:
			_level_bus(bus, float(_levels.get(LEVELS[bus])))
	else:
		for bus: StringName in [SFX, AMBIENCE]:
			_level_bus(bus, 1.0)


static func is_ducked() -> bool:
	return _ducked


## A bus's level in dB as it stands, for the settings check (docs/UI_FLOW.md §7).
static func bus_db(bus: StringName) -> float:
	var index := AudioServer.get_bus_index(bus)
	return AudioServer.get_bus_volume_db(index) if index >= 0 else NAN


## How many voices are in use. Read by the checks and by the debug overlay.
func busy() -> int:
	var count := 0
	for voice in _voices:
		if voice.playing:
			count += 1
	return count


func waiting() -> int:
	return _pending.size()
