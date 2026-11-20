extends GdUnitTestSuite
## The menus' kit (M14, docs/UI_FLOW.md §1-§2): the stack, the pages every key builds, the words
## in lines.json, the glyphs, the scale, the closed session and the music's drop.
##
## tools/menu_check.sh drives the whole game by pad; this is the part of it that is pure enough
## to ask without a window or a session.

var _stack: MenuStack
## The root's size before a hover test widened it, to put back after.
var _root_was := Vector2i.ZERO


func before_test() -> void:
	_stack = auto_free(MenuStack.new()) as MenuStack
	add_child(_stack)


func after_test() -> void:
	Lines.forget()
	if _root_was != Vector2i.ZERO:
		get_tree().root.size = _root_was
		_root_was = Vector2i.ZERO


# --- The stack ---

func test_a_page_over_another_hides_it_and_brings_the_focus_back() -> void:
	var base := auto_free(Button.new()) as Button
	add_child(base)
	_stack.base = [base]
	base.grab_focus()
	var one := MenuPage.new()
	one.title = "One"
	_stack.push(one)
	assert_bool(base.visible).is_false()
	var two := MenuPage.new()
	two.title = "Two"
	_stack.push(two)
	assert_bool(one.visible).is_false()
	assert_object(_stack.top()).is_same(two)
	_stack.pop()
	assert_bool(one.visible).is_true()
	_stack.pop()
	assert_bool(base.visible).is_true()
	await await_idle_frame()
	assert_object(get_viewport().gui_get_focus_owner()).is_same(base)


func test_the_route_is_the_keys_of_the_pages_up() -> void:
	for key: String in ["lists", "open_field", "join"]:
		_stack.push(MenuPages.make(key))
	assert_array(Array(_stack.route())).is_equal(["lists", "open_field", "join"])
	# A confirm is not a stop on a route.
	_stack.push(ConfirmPage.new())
	assert_int(_stack.route().size()).is_equal(3)


func test_cancel_on_a_page_takes_it_off() -> void:
	var page := MenuPage.new()
	_stack.push(page)
	var event := InputEventAction.new()
	event.action = &"ui_cancel"
	event.pressed = true
	page._unhandled_input(event)
	await await_idle_frame()
	assert_int(_stack.depth()).is_equal(0)


# --- Every page ---

const KEYS := ["ride_alone", "duel", "lists", "couch", "open_field", "host", "join",
	"yard", "spar", "custom", "armory", "tinkerer"]


func test_every_key_builds_a_page_with_a_title_a_breadcrumb_and_a_status() -> void:
	for key: String in KEYS:
		var page := MenuPages.make(key)
		assert_object(page).override_failure_message("no page for %s" % key).is_not_null()
		assert_str(String(page.key)).is_equal(key)
		assert_str(page.title).override_failure_message("%s has no title" % key).is_not_empty()
		assert_str(page.discord).override_failure_message("%s has no Discord status" % key).is_not_empty()
		assert_bool(page.crumbs.is_empty()).override_failure_message("%s has no breadcrumb" % key).is_false()
		page.free()


func test_the_breadcrumb_uses_the_plain_names() -> void:
	assert_str(" › ".join(MenuPages.crumbs_for("host"))).is_equal("Multiplayer › Private › Host")


func test_every_tile_has_words_in_lines_json() -> void:
	# The tiers are DUEL_KEYS (M19), so a seventh tier is checked without touching this list; so
	# are the styles.
	var ids: Array = ["ride_alone", "lists", "yard", "armory", "tinkerer", "rage_quit", "duel",
			"long_road", "story", "tourney", "couch", "open_field", "casual", "ranked", "host", "join", "pell",
			"moving", "spar", "custom", "ride", "host_go",
			"join_go", "couch_next", "resume", "leave", "ready", "unready", "start", "leave_room",
			"close_room", "fill_bots", "kick", "chat", "to_room", "ride_again", "change_setup",
			"main_menu", "watch", "style_random", "choose_knight", "choose_chair"]
	ids.append_array(BotDifficulty.DUEL_KEYS)
	for style: int in BotStyle.PICKS:
		ids.append(BotStyle.name_of(style))
	for id: String in ids:
		var words := Lines.label(id)
		# A missing label reads as its key and no subtitle (Lines.label), so the subtitle is what
		# says the line is really there.
		assert_str(words[1]).override_failure_message("%s has no line in lines.json" % id).is_not_empty()


## The Lists (v0.16.1): matchmaking first, both locked, and the page opens on the first tile that
## goes somewhere.
func test_the_lists_lead_with_matchmaking_and_open_on_it() -> void:
	_wide_root()
	var page := MenuPages.make("lists") as TilePage
	_stack.push(page)
	await _frames(3)
	var ids: Array = []
	for c in page.body.get_children():
		if c is Button:
			ids.append(String(c.get_meta(&"id")))
	# The GRAND TOURNEY sits third, after the two jousts (M27).
	assert_array(ids).is_equal(["casual", "ranked", "grand", "open_field", "couch"])
	# Live from M26: nothing on this page is locked, so it opens on its first tile.
	assert_bool(bool(page.tile("casual").get_meta(&"locked", false))).is_false()
	assert_bool(bool(page.tile("ranked").get_meta(&"locked", false))).is_false()
	assert_bool(bool(page.tile("grand").get_meta(&"locked", false))).is_false()
	assert_object(get_viewport().gui_get_focus_owner()).is_same(page.tile("casual"))


func test_every_locked_tile_has_a_joke() -> void:
	# STORY took the Long Road's place as the locked tile at M21; the Long Road and the tourney are
	# open and need no joke, though the tourney's is kept - as Casual's and Ranked's are since M26.
	for id: String in ["story", "tourney", "casual", "ranked"]:
		assert_int(Lines.list("locked.%s" % id).size()).is_greater(0)
	assert_int(Lines.list("locked.long_road").size()).is_equal(0)


func test_a_splash_does_not_repeat_until_the_deck_is_out() -> void:
	var all := Lines.list("splash")
	assert_int(all.size()).is_greater_equal(40)
	var seen := {}
	for i in all.size():
		var line := Lines.deal("splash")
		assert_bool(seen.has(line)).override_failure_message("%s came round twice" % line).is_false()
		seen[line] = true


func test_a_pruned_line_shows_its_key_rather_than_nothing() -> void:
	assert_str(Lines.title("no_such_page")).is_not_empty()
	assert_str(Lines.label("no_such_tile")[0]).is_equal("NO_SUCH_TILE")


# --- Glyphs ---

func test_every_prompt_has_a_glyph_in_every_family() -> void:
	for family: String in Glyphs.FAMILIES:
		for what: String in ["confirm", "cancel", "change", "tabs", "delete", "favourite"]:
			for id in Glyphs.inputs(what, family):
				assert_object(Glyphs.texture(family, id)).override_failure_message(
					"%s has no %s glyph for %s" % [family, id, what]).is_not_null()


func test_a_playstation_pad_is_told_apart_by_its_name() -> void:
	# A device that is not connected reads as no name at all: Xbox-style, the default.
	assert_str(Glyphs.family_of_pad(7)).is_equal("xbox")
	var ps := InputEventJoypadButton.new()
	ps.device = 7
	ps.pressed = true
	Glyphs.note(ps)
	assert_str(Glyphs.last_family).is_equal("xbox")
	var key := InputEventKey.new()
	key.pressed = true
	Glyphs.note(key)
	assert_str(Glyphs.last_family).is_equal("keyboard")


# --- The scale ---

func test_the_text_is_a_whole_multiple_of_the_pixel_face() -> void:
	var saved := UiKit.settings
	UiKit.settings = GameSettings.new()
	UiKit.refit(Vector2(1280, 800))
	assert_int(UiKit.body_scale()).is_equal(2)
	assert_int(UiKit.gamer_size() % UiKit.GAMER_LINE).is_equal(0)
	assert_int(UiKit.title_size(1) % UiKit.BLACK_LINE).is_equal(0)
	UiKit.refit(Vector2(1920, 1080))
	assert_int(UiKit.body_scale()).is_equal(3)
	UiKit.settings.text_size = 0
	UiKit.refit(Vector2(1280, 800))
	assert_int(UiKit.body_scale()).is_equal(1)
	UiKit.settings.text_size = 2
	UiKit.refit(Vector2(1280, 800))
	assert_int(UiKit.body_scale()).is_equal(3)
	UiKit.settings = saved
	UiKit.refit(Vector2(1280, 800))


# --- A closed session ---

## [b]No port on the LAN, and nobody can join[/b] (docs/UI_FLOW.md §5): loopback, a port the
## system picks rather than 47910, and every connection refused.
func test_a_closed_session_listens_on_loopback_only_and_refuses_peers() -> void:
	var t := ENetTransport.shut()
	assert_int(t.host(NetTransport.DEFAULT_PORT, 4)).is_equal(OK)
	assert_str(t.bind_address).is_equal("127.0.0.1")
	assert_bool((t.peer() as ENetMultiplayerPeer).refuse_new_connections).is_true()
	assert_str(t.describe()).contains("closed on 127.0.0.1:")
	assert_str(t.describe()).not_contains(":%d," % NetTransport.DEFAULT_PORT)
	t.close()


func test_an_ordinary_host_still_listens_everywhere() -> void:
	var t := ENetTransport.new()
	assert_bool(t.closed).is_false()
	assert_str(t.bind_address).is_equal("*")


# --- The music ---

## The drop waits for the next bar line and holds for DROP_BARS, then the fanfare comes back.
func test_the_drop_lands_on_the_next_bar_and_holds() -> void:
	var music := auto_free(MenuMusic.new()) as MenuMusic
	music.dry = true
	add_child(music)
	music.start()
	assert_bool(music.dropped()).is_false()
	music.drop()
	var drop: Dictionary = music.events[-1]
	assert_str(String(drop.what)).is_equal("drop")
	assert_int(int(drop.bar)).is_equal(music.bar() + 1)
	assert_bool(music.dropped()).override_failure_message("the drop cut in mid-bar").is_false()
	# Asked again while dropping, it carries on rather than starting over.
	var count := music.events.size()
	music.drop()
	assert_int(music.events.size()).is_equal(count)


# --- The mouse moves the focus (v0.16.1) ---

## Held the focus whatever the mouse does: the Reins waiting for a key, in miniature.
class HeldPage extends MenuPage:
	func holds_focus() -> bool:
		return true


## A headless root is 64x64 (see tests/menu/menu_check.gd); nothing lays out in that.
func _wide_root() -> void:
	if _root_was == Vector2i.ZERO:
		_root_was = get_tree().root.size
	get_tree().root.size = Vector2i(1280, 800)


func _frames(n: int) -> void:
	for i in n:
		await await_idle_frame()


## Two buttons as the stack's base, the first focused: the main menu's column, in miniature.
func _column() -> Array[Button]:
	_wide_root()
	var box := auto_free(VBoxContainer.new()) as VBoxContainer
	box.position = Vector2(100, 100)
	add_child(box)
	var out: Array[Button] = []
	for text: String in ["One", "Two"]:
		var b := Button.new()
		b.text = text
		b.custom_minimum_size = Vector2(240, 48)
		box.add_child(b)
		out.append(b)
	_stack.base = [box]
	await _frames(2)
	out[0].grab_focus()
	return out


func _move_to(at: Vector2, mask := 0) -> void:
	var m := InputEventMouseMotion.new()
	m.position = at
	m.global_position = at
	m.relative = Vector2(4, 0)
	m.button_mask = mask
	get_viewport().push_input(m)
	await _frames(2)


func _middle(c: Control) -> Vector2:
	return c.get_global_rect().get_center()


func _focus() -> Control:
	return get_viewport().gui_get_focus_owner()


func test_the_mouse_moves_the_focus_to_what_it_is_over() -> void:
	var col := await _column()
	await _move_to(_middle(col[1]))
	assert_object(_focus()).is_same(col[1])
	await _move_to(_middle(col[0]))
	assert_object(_focus()).is_same(col[0])


## Empty space leaves the focus where it was.
func test_the_mouse_over_nothing_leaves_the_focus_alone() -> void:
	var col := await _column()
	await _move_to(Vector2(900, 600))
	assert_object(_focus()).is_same(col[0])


## The lobby room rebuilds its rows under a resting cursor; only a move may take the focus.
func test_a_button_built_under_a_resting_cursor_does_not_take_the_focus() -> void:
	var col := await _column()
	await _move_to(Vector2(700, 300))
	var late := auto_free(Button.new()) as Button
	late.text = "Late"
	late.position = Vector2(650, 280)
	late.size = Vector2(120, 48)
	add_child(late)
	_stack.base.append(late)
	await _frames(3)
	# And a motion that goes nowhere, as the engine sends on a warp or a change of mouse mode.
	var still := InputEventMouseMotion.new()
	still.position = Vector2(700, 300)
	still.global_position = still.position
	get_viewport().push_input(still)
	await _frames(2)
	assert_object(_focus()).is_same(col[0])


## A slider being dragged keeps the focus however far the cursor wanders.
func test_a_held_button_keeps_the_focus() -> void:
	var col := await _column()
	await _move_to(_middle(col[1]), MOUSE_BUTTON_MASK_LEFT)
	assert_object(_focus()).is_same(col[0])


func test_a_field_being_typed_in_keeps_the_focus() -> void:
	var col := await _column()
	var field := LineEdit.new()
	field.custom_minimum_size = Vector2(240, 40)
	col[0].get_parent().add_child(field)
	await _frames(2)
	field.grab_focus()
	field.edit()
	assert_bool(field.is_editing()).is_true()
	await _move_to(_middle(col[1]))
	assert_object(_focus()).is_same(field)


func test_a_page_that_holds_the_focus_keeps_it() -> void:
	_wide_root()
	var page := HeldPage.new()
	page.title = "Held"
	_stack.push(page)
	var a := page.add_row(UiKit.button("A", func() -> void: pass)) as Button
	var b := page.add_row(UiKit.button("B", func() -> void: pass)) as Button
	page.chain(false)
	await _frames(3)
	a.grab_focus()
	await _move_to(_middle(b))
	assert_object(_focus()).is_same(a)


## The Reins hold it exactly while they wait for a key.
func test_the_reins_hold_the_focus_while_capturing() -> void:
	var reins := BindingsPage.new()
	assert_bool(reins.holds_focus()).is_false()
	reins._capture = {"action": &"fire"}
	assert_bool(reins.holds_focus()).is_true()
	reins.free()


func test_the_mouse_moves_the_focus_on_a_page_of_tiles() -> void:
	_wide_root()
	var page := MenuPages.make("lists") as TilePage
	_stack.push(page)
	await _frames(3)
	assert_object(_focus()).is_same(page.tile("casual"))
	await _move_to(_middle(page.tile("couch")))
	assert_object(_focus()).is_same(page.tile("couch"))
	await _move_to(_middle(page.tile("ranked")))
	assert_object(_focus()).is_same(page.tile("ranked"))


## The labels on a plaque pass the mouse to the plaque; only the current tab is a target.
func test_what_the_mouse_would_focus() -> void:
	_wide_root()
	var plaque := auto_free(UiKit.plaque("RIDE", "Single player", Callable())) as Button
	add_child(plaque)
	var tabs := auto_free(TabRow.new(PackedStringArray(["One", "Two"]))) as TabRow
	add_child(tabs)
	await _frames(2)
	assert_object(MenuStack.hover_target(plaque.get_node(^"Text/Name") as Control)).is_same(plaque)
	assert_object(MenuStack.hover_target(tabs.button(0))).is_same(tabs.button(0))
	assert_object(MenuStack.hover_target(tabs.button(1))).is_null()
	assert_object(MenuStack.hover_target(null)).is_null()


# --- The way in (v0.16.1) ---

## No engine logo before the game's own: the window is the house near-black until the first frame.
func test_the_godot_splash_is_off() -> void:
	assert_bool(bool(ProjectSettings.get_setting("application/boot_splash/show_image", true))).is_false()


## The intro's emblem and wordmark are gone before the backdrop starts to lift, so the logo never
## hangs half-seen over the main menu.
func test_the_intro_art_leaves_before_the_backdrop() -> void:
	var intro := auto_free(IntroSting.new()) as IntroSting
	add_child(intro)
	intro.set_process(false)
	intro._process(IntroSting.LENGTH - IntroSting.FADE - IntroSting.ART_OUT - 0.05)
	assert_float(intro._emblem.modulate.a).is_equal_approx(1.0, 0.001)
	assert_float(intro._word.modulate.a).is_equal_approx(1.0, 0.001)
	assert_float(intro.modulate.a).is_equal_approx(1.0, 0.001)
	# Just past where the backdrop starts to go: the art is already out.
	intro._process(IntroSting.ART_OUT + 0.06)
	assert_float(intro._emblem.modulate.a).is_equal(0.0)
	assert_float(intro._word.modulate.a).is_equal(0.0)
	assert_float(intro.modulate.a).is_greater(0.9)


## A page whose way out asks first (v0.26.1): its on-screen Back button goes through back(), as B
## does, instead of only closing the page. The Pavilion's Leave closed the page and left the player
## on the server, unready, until the ready cap started the match.
class AskingPage extends MenuPage:
	var asked := 0

	func _init() -> void:
		back_text = "Leave"
		back_button_asks = true

	func back() -> void:
		asked += 1


func test_a_back_button_that_asks_goes_through_back() -> void:
	_wide_root()
	var page := AskingPage.new()
	_stack.push(page)
	await _frames(2)
	var closed := [false]
	page.closed.connect(func() -> void: closed[0] = true)
	page.back_button.pressed.emit()
	assert_int(page.asked).is_equal(1)
	assert_bool(closed[0]).is_false()
	# The plain page's button still just closes it.
	var plain := MenuPage.new()
	_stack.push(plain)
	await _frames(2)
	var plain_closed := [false]
	plain.closed.connect(func() -> void: plain_closed[0] = true)
	plain.back_button.pressed.emit()
	assert_bool(plain_closed[0]).is_true()


func test_the_pavilions_leave_button_asks() -> void:
	assert_bool((auto_free(RoomPage.new()) as RoomPage).back_button_asks).is_true()

