extends Control
class_name MenuStack
## Pages over one another (M14, docs/UI_FLOW.md §1): push and pop, only the top one shows, and
## when it goes the one under comes back with the focus where it was. Ported from nOSS
## (game/ui/page/menu_stack.gd); what is new here is everything a page shares rather than owns:
##
## - [b]the theme[/b], set on this node and inherited by every page, refitted when the window
##   changes size (UiKit.refit);
## - [b]the voice[/b] ([member sound]): a move on every focus change, a tick on every press;
## - [b]the MLG layer[/b] ([UiFx]): a hitmarker where the focus lands and a flash on a press;
## - [b]which glyphs to show[/b]: every input passing through notes its device (Glyphs.note);
## - [b]the mouse moves the focus[/b] (v0.16.1): pointing at a control focuses it, so there is only
##   ever one highlight, and it ticks and hitmarks the way a d-pad move does ([method _hover]).
##
## The base - the main menu's own column, or the pause menu's - is shown while no page is up.

## The last page went: the base is back.
signal emptied
## The page on top changed (Discord reads it; docs/UI_FLOW.md §6).
signal top_changed(page: Control)

## Shown while no page is up, hidden under the first page.
var base: Array[CanvasItem] = []
## Called when the base comes back and nothing it had focused is there to return to - a route
## rebuilt after a match pushes its pages before anything on the base had the focus.
var refocus_base := Callable()
## The menus' voice. Silent until somebody hands it a mixer.
var sound := UiSound.through(null)
var fx: UiFx

var _entries: Array[Dictionary] = []
var _base_focus := 0


func _init() -> void:
	name = "MenuStack"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Every pixel in the menus is a sprite drawn at a whole scale: nearest, or they smear.
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	theme = UiKit.theme()


func _ready() -> void:
	fx = UiFx.new()
	add_child(fx)
	get_viewport().size_changed.connect(_refit)
	get_viewport().gui_focus_changed.connect(_on_focus_changed)
	_refit()


func _input(event: InputEvent) -> void:
	Glyphs.note(event)
	var motion := event as InputEventMouseMotion
	if motion != null and motion.relative != Vector2.ZERO and motion.button_mask == 0:
		# Deferred: this runs before the GUI has seen the motion, so what is under the cursor is
		# still what was under it last time.
		_hover.call_deferred()
	# [b]A key or a pad puts a tooltip away before the GUI sees the press (M15).[/b] A tooltip is
	# a popup, and a popup closes on ui_cancel and swallows it - so a pad player's first Back did
	# nothing whenever one was up. And one is up more often than a cursor moves: a page lays itself
	# out from the origin, so a cursor resting there "hovers" whatever is built under it, and the
	# lobby room rebuilds its rows on every ready and every line of chat. Found by
	# tools/menu_check.sh, whose first B on the Pavilion went nowhere.
	#
	# Hiding the popup is not enough: the viewport still holds it as its tooltip, and still spends
	# the next cancel on closing it (measured: d-pad presses pass, the cancel does not). So while a
	# tooltip is about, this stack takes the cancel itself and gives it to the page it meant.
	if (event is InputEventKey or event is InputEventJoypadButton) and event.is_pressed():
		var tips := UiKit.hide_tooltips(self)
		var page := top() as MenuPage
		if tips > 0 and page != null and page.is_visible_in_tree() and event.is_action_pressed(&"ui_cancel"):
			var focus := UiKit.focus_owner(page)
			if not (focus is LineEdit and (focus as LineEdit).is_editing()):
				get_viewport().set_input_as_handled()
				page.back()


func _refit() -> void:
	UiKit.refit(get_viewport_rect().size)


## Puts `page` on top, hiding the one under it.
func push(page: Control) -> Control:
	var focus := UiKit.focus_owner(self) if is_inside_tree() else null
	var id := focus.get_instance_id() if focus else 0
	if _entries.is_empty():
		_base_focus = id
		for c in base:
			if is_instance_valid(c):
				c.visible = false
	else:
		var below: Dictionary = _entries[-1]
		below.focus = id
		(below.page as Control).visible = false
	_entries.append({"page": page, "focus": 0})
	if page.has_signal(&"closed"):
		page.connect(&"closed", close.bind(page))
	add_child(page)
	if fx:
		move_child(fx, -1)
	top_changed.emit(page)
	return page


## Takes the top page off.
func pop() -> void:
	if not _entries.is_empty():
		close(_entries[-1].page)


## Takes `page` off, and any over it; the one under comes back.
func close(page: Control) -> void:
	var i := index_of(page)
	if i < 0:
		return
	while _entries.size() > i:
		var gone: Control = _entries.pop_back().page
		if is_instance_valid(gone):
			gone.visible = false
			gone.queue_free()
	_show_top()


## Every page off (the base back).
func clear() -> void:
	if not _entries.is_empty():
		close(_entries[0].page)


func top() -> Control:
	return _entries[-1].page if not _entries.is_empty() else null


func pages() -> Array[Control]:
	var out: Array[Control] = []
	for e in _entries:
		out.append(e.page)
	return out


func depth() -> int:
	return _entries.size()


func index_of(page: Control) -> int:
	for i in _entries.size():
		if _entries[i].page == page:
			return i
	return -1


## The route to the top page, as the keys of every page on the way ("lists", "open_field",
## "join"). MenuMemory keeps it across a match, so leaving lands where the player launched from.
func route() -> PackedStringArray:
	var out := PackedStringArray()
	for e in _entries:
		var page := e.page as MenuPage
		if page != null and page.key != &"":
			out.append(String(page.key))
	return out


func _show_top() -> void:
	if _entries.is_empty():
		for c in base:
			if is_instance_valid(c):
				c.visible = true
		_restore(_base_focus, null)
		top_changed.emit(null)
		emptied.emit()
		return
	var e: Dictionary = _entries[-1]
	var page: Control = e.page
	page.visible = true
	_restore(e.focus, page)
	top_changed.emit(page)


func _restore(id: int, page: Control) -> void:
	var c := instance_from_id(id) as Control if id else null
	if c and c.is_inside_tree() and c.is_visible_in_tree():
		c.grab_focus()
	elif page is MenuPage:
		(page as MenuPage).focus_first()
	elif page == null and refocus_base.is_valid():
		refocus_base.call()


## [b]The mouse moves the focus (v0.16.1).[/b] Hover used to change nothing a player could see:
## the theme kept the neon for the focus alone, so a resting mouse would not read as a second one.
## Now the control under a moving cursor takes the focus, and the one highlight follows whichever
## of the mouse, the keys and the pad moved last; the tick and the hitmarker come from
## [method _on_focus_changed], as they do for a d-pad move.
##
## Only on a real move, called from [method _input]: the lobby room rebuilds its rows under a
## resting cursor on every chat line, and a pad player's focus must not jump to whatever lands
## there. And not with a button held (a slider being dragged keeps it), not while the mouse is
## captured (it is aiming), not away from a field being typed in, and not while the page on top
## holds the focus ([method MenuPage.holds_focus]: the Reins waiting for a key).
func _hover() -> void:
	if not is_inside_tree() or not is_visible_in_tree() or Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
		return
	var page := top() as MenuPage
	if page != null and page.holds_focus():
		return
	var target := hover_target(get_viewport().gui_get_hovered_control())
	if target == null or target.has_focus() or not _owns(target):
		return
	var focus := UiKit.focus_owner(self)
	if focus is LineEdit and (focus as LineEdit).is_editing():
		return
	target.grab_focus()


## What the mouse over `c` would focus: the nearest control at or above it that the d-pad could
## reach. A tab other than the current one is left to its own hover tint - the bumpers and a click
## change tabs, and only the current tab is in a page's focus chain.
static func hover_target(c: Control) -> Control:
	while c != null:
		if c is ScrollBar:
			return null
		if c.focus_mode != Control.FOCUS_NONE and (c is BaseButton or c is Range or c is LineEdit) \
				and c.is_visible_in_tree():
			if c is BaseButton and (c as BaseButton).disabled:
				return null
			var tabs := c.get_parent().get_parent() as TabRow if c.get_parent() != null else null
			if tabs != null and tabs.button() != c:
				return null
			return c
		c = c.get_parent() as Control
	return null


## Whether `c` is on one of this stack's pages or its base.
func _owns(c: Control) -> bool:
	return is_ancestor_of(c) or base.any(func(b: CanvasItem) -> bool:
		return is_instance_valid(b) and b.is_ancestor_of(c))


func _on_focus_changed(c: Control) -> void:
	if c == null or not c.is_visible_in_tree():
		return
	# Its pages, or its base (the main menu's buttons, the pause menu's panel).
	if not _owns(c):
		return
	sound.move()
	if fx:
		fx.marker(c)
