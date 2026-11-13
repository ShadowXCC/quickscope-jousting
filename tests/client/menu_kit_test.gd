extends GdUnitTestSuite
## The menus' kit (M14, docs/UI_FLOW.md §1-§2): the stack, the pages every key builds, the words
## in lines.json, the glyphs, the scale, the closed session and the music's drop.
##
## tools/menu_check.sh drives the whole game by pad; this is the part of it that is pure enough
## to ask without a window or a session.

var _stack: MenuStack


func before_test() -> void:
	_stack = auto_free(MenuStack.new()) as MenuStack
	add_child(_stack)


func after_test() -> void:
	Lines.forget()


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
	assert_str(" › ".join(MenuPages.crumbs_for("host"))).is_equal("Multiplayer › Online casual › Host")


func test_every_tile_has_words_in_lines_json() -> void:
	for id: String in ["ride_alone", "lists", "yard", "armory", "tinkerer", "rage_quit", "duel",
			"long_ride", "tourney", "couch", "open_field", "ranked", "host", "join", "pell",
			"moving", "spar", "custom", "squire", "knight", "champion", "ride", "host_go",
			"join_go", "couch_next", "resume", "leave", "ready", "unready", "start", "leave_room",
			"close_room", "fill_bots", "kick", "chat", "to_room", "ride_again", "change_setup",
			"main_menu", "watch"]:
		var words := Lines.label(id)
		# A missing label reads as its key and no subtitle (Lines.label), so the subtitle is what
		# says the line is really there.
		assert_str(words[1]).override_failure_message("%s has no line in lines.json" % id).is_not_empty()


func test_every_locked_tile_has_a_joke() -> void:
	for id: String in ["long_ride", "tourney", "ranked"]:
		assert_int(Lines.list("locked.%s" % id).size()).is_greater(0)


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
