extends Control
class_name IntroSting
## The intro (M14, docs/UI_FLOW.md §3): about three seconds - the emblem slams in, the airhorn
## goes, sparkles, and the wordmark arrives in its rainbow outline. Any input skips it. It plays
## once per launch, never on the way back from a match, and Settings can turn it off; Reduced
## flashing keeps it but takes out the shake and the flash.
##
## [b]The art leaves before the backdrop does (v0.16.1).[/b] It used to fade with it, so for the
## last third of a second the big emblem hung half-seen over the main menu. Now the emblem and the
## wordmark are gone by the time the backdrop starts to lift, and only the menu shows through.

signal finished

const LENGTH := 3.0
const SLAM_AT := 0.28
const HORN_AT := 0.4
const WORD_AT := 0.95
const FADE := 0.35
## The emblem and the wordmark fade over this, ending where [constant FADE] begins.
const ART_OUT := 0.2

var sound: UiSound

var _t := 0.0
var _bg: ColorRect
var _flash: ColorRect
var _emblem: TextureRect
var _word: TextureRect
var _sparks: Array[TextureRect] = []
var _slammed := false
var _horned := false
var _worded := false
var _done := false


func _ready() -> void:
	name = "Intro"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	_bg = ColorRect.new()
	_bg.color = UiKit.PANEL
	_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bg)
	_emblem = TextureRect.new()
	_emblem.texture = load("res://resources/branding/logo.png") as Texture2D
	_emblem.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_emblem.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_emblem.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_emblem.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_emblem.modulate.a = 0.0
	add_child(_emblem)
	_word = TextureRect.new()
	_word.texture = UiKit.art("wordmark", maxi(3, UiKit.frame_scale() + 2))
	_word.stretch_mode = TextureRect.STRETCH_KEEP
	_word.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_word.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_word.modulate.a = 0.0
	add_child(_word)
	for i in 6:
		var s := TextureRect.new()
		s.texture = UiKit.art("sparkle", UiKit.frame_scale() + 1)
		s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		s.mouse_filter = Control.MOUSE_FILTER_IGNORE
		s.modulate.a = 0.0
		add_child(s)
		_sparks.append(s)
	_flash = ColorRect.new()
	_flash.color = Color(1, 1, 1, 0)
	_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_flash)
	print("[menu] intro")


func _process(delta: float) -> void:
	if _done:
		return
	_t += delta
	var view := size
	var side := minf(view.x, view.y) * 0.42
	var calm := UiKit.reduced_flashing()
	# The emblem: huge and invisible, then slammed down to its size at SLAM_AT.
	var land := clampf(_t / SLAM_AT, 0.0, 1.0)
	var scale := lerpf(3.2, 1.0, land * land)
	_emblem.size = Vector2(side, side) * scale
	var shake := Vector2.ZERO
	if _slammed and not calm and _t < SLAM_AT + 0.3:
		var k := (SLAM_AT + 0.3 - _t) / 0.3 * UiKit.px(14)
		shake = Vector2(sin(_t * 97.0), cos(_t * 71.0)) * k
	_emblem.position = (view - _emblem.size) / 2.0 - Vector2(0, side * 0.18) + shake
	var art := 1.0 - clampf((_t - (LENGTH - FADE - ART_OUT)) / ART_OUT, 0.0, 1.0)
	_emblem.modulate.a = land * art
	if not _slammed and _t >= SLAM_AT:
		_slammed = true
		if sound != null:
			sound.slam()
		if not calm:
			_flash.color.a = 0.65
	if not _horned and _t >= HORN_AT:
		_horned = true
		if sound != null:
			sound.big()
	_flash.color.a = maxf(0.0, _flash.color.a - delta * 3.0)
	# The wordmark under it, popping in with the sparkle.
	if not _worded and _t >= WORD_AT:
		_worded = true
		if sound != null:
			sound.sparkle()
	var w := clampf((_t - WORD_AT) / 0.2, 0.0, 1.0)
	_word.modulate.a = w * art
	var wsize := _word.texture.get_size() if _word.texture else Vector2.ZERO
	_word.size = wsize
	_word.pivot_offset = wsize / 2.0
	_word.scale = Vector2.ONE * lerpf(1.4, 1.0, w)
	_word.position = Vector2((view.x - wsize.x) / 2.0, _emblem.position.y + side + UiKit.px(12))
	for i in _sparks.size():
		var s := _sparks[i]
		var phase := _t - WORD_AT - 0.08 * i
		s.modulate.a = 0.0 if calm or phase < 0.0 else maxf(0.0, 1.0 - phase / 0.6) * art
		var angle := TAU * i / _sparks.size() + _t
		s.position = view / 2.0 + Vector2(cos(angle), sin(angle)) * side * (0.55 + phase * 0.4) - s.size / 2.0
	# Out: the backdrop lifts once the art has gone.
	var out := clampf((_t - (LENGTH - FADE)) / FADE, 0.0, 1.0)
	modulate.a = 1.0 - out
	if _t >= LENGTH:
		finish()


func _input(event: InputEvent) -> void:
	if _done:
		return
	if (event is InputEventKey or event is InputEventJoypadButton or event is InputEventMouseButton) \
			and event.is_pressed() and _t > 0.15:
		get_viewport().set_input_as_handled()
		finish()


func finish() -> void:
	if _done:
		return
	_done = true
	MenuMemory.intro_played = true
	finished.emit()
	queue_free()
