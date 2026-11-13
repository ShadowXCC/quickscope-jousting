extends RefCounted
class_name UiSound
## The menus, out loud (v0.13.3).
##
## [b]One helper for every screen, so that three menus cannot become three
## different clicks.[/b] The lobby, the armory and the pause menu were built at
## three different milestones and wire their controls three different ways;
## what they now share is this, which decides what a move and a confirm sound
## like exactly once.
##
## [b]Flat on the herald bus, because a menu is not in the world.[/b] It has no
## position, no distance and no delay - the same call the hit marker makes
## through [method AudioMixer.play_flat], whose own documentation has said "the
## menus" since M11 while nothing played one.
##
## [b]A null mixer is not an error.[/b] A headless run has no mixer at all and
## every screen here is built on the assumption that it might be looked at
## rather than that it is - so every method is a no-op without one, and no
## caller has to ask.

## How loud a menu is. The move is well under the confirm: it fires on every
## step through a list and a list is walked quickly, while a confirm happens
## once and is the one the player is waiting to hear.
const MOVE_DB := -13.0
const CONFIRM_DB := -7.0
## M14's: the hitmarker tick on a select, the airhorn on a big confirm (Ride, Host, Join,
## Ready), the buzz on a locked tile (docs/UI_FLOW.md §2.3).
const TICK_DB := -6.0
const AIRHORN_DB := -8.0
const DENIED_DB := -6.0

## The bus every menu sound plays on. Its own from M14, with its own slider, rather than the
## herald's: turning the herald down should not silence the menus.
const BUS := AudioMixer.MENU

var _mixer: AudioMixer


## A menu voice through [param mixer], which may be null.
static func through(mixer: AudioMixer) -> UiSound:
	var out := UiSound.new()
	out._mixer = mixer
	return out


## Start speaking through [param mixer].
##
## [b]Set after the fact rather than at construction, so that the wiring does
## not have to wait for it.[/b] A screen connects its controls to this object
## in [method Node._ready] and is handed a mixer separately - by [Boot] for the
## lobby and the armory, by [TournamentGrounds] for the pause menu, and by
## nobody at all on a headless run. Replacing the object instead would leave
## every one of those connections pointing at the one it replaced.
func use(mixer: AudioMixer) -> void:
	_mixer = mixer


## The selection moved.
##
## [b]Silent while the mouse is down, which is what stops a click making two
## sounds.[/b] Clicking a button gives it focus and then presses it, so the
## move and the confirm would both fire for one action. A pad or the arrow keys
## never have a button held while the focus moves, so the sound they make is
## the one this is for.
func move() -> void:
	if _mixer == null or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		return
	_mixer.play_flat(SoundBank.UI_MOVE, BUS, MOVE_DB)


## Something was chosen.
func confirm() -> void:
	if _mixer == null:
		return
	_mixer.play_flat(SoundBank.UI_CONFIRM, BUS, CONFIRM_DB)


## A row was selected: the hitmarker tick (M14).
func select() -> void:
	if _mixer == null:
		return
	_mixer.play_flat(SoundBank.UI_TICK, BUS, TICK_DB)


## A big confirm: Ride, Host, Join, Ready. The airhorn.
func big() -> void:
	if _mixer == null:
		return
	_mixer.play_flat(SoundBank.UI_TICK, BUS, TICK_DB)
	_mixer.play_flat(SoundBank.AIRHORN, BUS, AIRHORN_DB)


## A locked tile was pressed.
func denied() -> void:
	if _mixer == null:
		return
	_mixer.play_flat(SoundBank.DENIED, BUS, DENIED_DB)


## The intro's two: the emblem landing, and the wordmark's glitter.
func slam() -> void:
	if _mixer != null:
		_mixer.play_flat(SoundBank.INTRO_SLAM, BUS, -3.0)


func sparkle() -> void:
	if _mixer != null:
		_mixer.play_flat(SoundBank.SPARKLE, BUS, -8.0)


## [method confirm] for the signals that carry a value - [signal
## OptionButton.item_selected], [signal BaseButton.toggled] and [signal
## LineEdit.text_submitted] all say what was chosen, and none of it changes the
## sound.
func chose(_value: Variant) -> void:
	confirm()


## Click as each control in [param chain] takes focus.
##
## The chain is a focus ring as [code]PauseMenu._wire_focus[/code] builds one:
## the controls a pad walks between. Anything that is not a [Control] is
## skipped rather than refused, so a caller can pass the same array it wires.
func walk(chain: Array) -> void:
	for entry: Variant in chain:
		var control := entry as Control
		if control != null and not control.focus_entered.is_connected(move):
			control.focus_entered.connect(move)


## Click when any of [param buttons] is pressed.
func press(buttons: Array) -> void:
	for entry: Variant in buttons:
		var button := entry as BaseButton
		if button != null and not button.pressed.is_connected(confirm):
			button.pressed.connect(confirm)
