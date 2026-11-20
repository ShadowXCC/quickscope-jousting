extends Node
## M26's done-when, driven (docs/DESIGN.md "Online play"): a player queueing from the real menus,
## against the real service on Docker Compose, riding on a game server Compose started for them. See
## tools/queue_check.sh, which brings the service up and runs these two or three at a time.
##
## [b]The real game from Boot[/b]: the Online autoload signs in with the stand-in Steam
## ([code]--fake-steam=N:NAME[/code]) at [code]--service=URL[/code], the queue page's FIND A JOUST,
## the accept prompt, Boot's matchmade launch, the arena, the Reckoning's REQUEUE / REMATCH / BACK TO
## THE LISTS. What the driver adds is hands - it presses the pages' own buttons by their methods, and
## hangs a champion [BotRider] off the player's rider so a match ends inside a check - and eyes: it
## prints what each page said.
##
##   --plan=casual          queue casual; accept; ride; REMATCH (both must); ride again; THE LISTS
##   --plan=casual-decline  as casual, but decline the first prompt and queue again
##   --plan=ranked          queue ranked (with --both, casual too); accept; ride first to 5; read
##                          the rating line; REQUEUE, and find the queue page queued again; CANCEL
##   --plan=interrupt       queue --queue=MODE, then start a local practice match; the prompt opens
##                          over the pause menu; accept; leave the match for the server; ride
##   --queue=casual|ranked  the queue for the interrupt plan, and the page for the 2v2 plans
##
## 2v2 (M28, tools/team_queue_check.sh):
##   --plan=duo-lead        INVITE A PARTNER (a party; its code to --code-file); once the partner is
##                          in, FIND A JOUST for both; accept; ride; THE LISTS
##   --plan=duo-join        JOIN BY CODE from --code-file; the leader queues; accept; ride
##   --plan=solo2           Size 2v2, Seat --role; FIND A JOUST; accept; ride. --knight: alone in
##                          casual, it reads the knight's countdown and rides with a knight second
##   --plan=couch           Size 2v2 on CASUAL with a second device seated: a couch pair; ride both
##   --role=either|primary|second  --code-file=PATH  --knight
##   --name=NAME            for the log
##   --timeout=SEC          the whole run

const BOOT := "res://scenes/boot.tscn"


func _ready() -> void:
	var driver := Driver.new()
	driver.name = "QueueCheckDriver"
	get_tree().root.add_child.call_deferred(driver)
	get_tree().change_scene_to_file.call_deferred(BOOT)


class Driver extends Node:
	var me := "Ann"
	var plan := "casual"
	var queue_mode := "casual"
	var both := false
	var timeout_sec := 900
	var role := "either"
	var code_file := ""
	var knight := false
	var checks := 0
	var failures := 0
	var _deadline := 0
	var _step := "starting"
	var _prompts := 0
	var _said: Array[String] = []
	## The last Reckoning read, by digest: a client's room counts no matches (only the server
	## concludes them), so a rematch's results are told apart by what they say.
	var _last_digest := ""

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		if DisplayServer.get_name() == "headless":
			get_tree().root.size = Vector2i(1280, 800)
		for arg in OS.get_cmdline_user_args():
			var value := arg.split("=", true, 1)[1] if arg.contains("=") else ""
			if arg.begins_with("--name="):
				me = value
			elif arg.begins_with("--plan="):
				plan = value
			elif arg.begins_with("--queue="):
				queue_mode = value
			elif arg == "--both":
				both = true
			elif arg.begins_with("--role="):
				role = value
			elif arg.begins_with("--code-file="):
				code_file = value
			elif arg == "--knight":
				knight = true
			elif arg.begins_with("--timeout="):
				timeout_sec = int(value)
		Engine.max_fps = 60
		_deadline = Time.get_ticks_msec() + timeout_sec * 1000
		Online.said.connect(func(line: String) -> void:
			_said.append(line)
			print("QUEUE %s heard: %s" % [me, line]))
		print("QUEUE %s plan=%s service=%s" % [me, plan, Online.url])
		_run.call_deferred()

	# --- Reporting ---

	func check(ok: bool, what: String) -> bool:
		checks += 1
		if not ok:
			failures += 1
		print("QUEUE %s %s %s" % [me, "ok  " if ok else "FAIL", what])
		return ok

	func finish() -> void:
		print("QUEUE %s done: %d checks, %d failures" % [me, checks, failures])
		Online.cancel()
		await wait(0.5)
		get_tree().quit(0 if failures == 0 else 1)

	func _process(_delta: float) -> void:
		if Time.get_ticks_msec() > _deadline:
			check(false, "timed out at: %s" % _step)
			_deadline = Time.get_ticks_msec() + 600000
			finish()
			return
		_keep_ready()
		_ride_bots()

	func until(cond: Callable, what: String, sec: float) -> bool:
		_step = what
		var end := Time.get_ticks_msec() + int(sec * 1000.0)
		while Time.get_ticks_msec() < end:
			if cond.call():
				return true
			await get_tree().process_frame
		return check(false, "%s within %.0f s" % [what, sec])

	func wait(sec: float) -> void:
		await get_tree().create_timer(sec, true, false, true).timeout

	# --- What there is to look at ---

	func boot() -> Boot:
		return get_tree().current_scene as Boot

	func arena() -> TournamentGrounds:
		return get_tree().current_scene as TournamentGrounds

	func sim() -> MatchSim:
		var a := arena()
		return a.get_node_or_null("MatchSim") as MatchSim if a != null else null

	func room() -> Room:
		var a := arena()
		return a.room() if a != null and a.is_inside_tree() else null

	func screen() -> RoomScreen:
		var a := arena()
		return a.room_screen() if a != null else null

	func top() -> MenuPage:
		var b := boot()
		return b.stack().top() as MenuPage if b != null and b.stack() != null else null

	func queue_page() -> QueuePage:
		return top() as QueuePage

	func found_page() -> FoundPage:
		if boot() != null:
			return top() as FoundPage
		var a := arena()
		if a == null:
			return null
		for s: MenuStack in [a.room_screen().stack if a.room_screen() != null else null, a.pause_menu().stack if a.pause_menu() != null else null]:
			if s != null and s.top() is FoundPage:
				return s.top() as FoundPage
		return null

	func matchmade() -> bool:
		return room() != null and room().matchmade

	func riding() -> bool:
		return matchmade() and room().phase == Room.Phase.RIDING

	func results() -> ResultsPage:
		var s := screen()
		return s.results_page if s != null and is_instance_valid(s.results_page) else null

	# --- Hands ---

	func _keep_ready() -> void:
		var s := sim()
		if plan == "pavilion-leave":
			return
		if s == null or not matchmade() or room().phase != Room.Phase.OPEN or room().concluded:
			return
		for slot in s.local_riders.size():
			if not s.is_ready(s.local_riders[slot].target_id()):
				s.set_local_ready(true, slot)

	func _ride_bots() -> void:
		var s := sim()
		if s == null or (not riding() and plan != "interrupt"):
			return
		for rider: Rider in s.local_riders:
			if rider.get_node_or_null("HarnessBot") == null:
				var brain := BotRider.new()
				brain.name = "HarnessBot"
				brain.setup(rider, s, BotDifficulty.from_key("champion"))
				rider.add_child(brain)

	# --- The run ---

	func _run() -> void:
		if not await until(func() -> bool: return top() != null or (boot() != null and boot().main_menu() != null), "the menus", 60.0):
			return finish()
		await wait(0.5)
		match plan:
			"interrupt":
				await _interrupt()
			"plain":
				await _plain()
			"wait":
				await _wait_banned()
			"pavilion-leave":
				await _pavilion_leave()
			"stay":
				await _stay()
			"decline-late":
				await _decline_late()
			"ranked":
				await _ranked()
			"duo-lead":
				await _duo_lead()
			"duo-join":
				await _duo_join()
			"solo2":
				await _solo2()
			"couch":
				await _couch()
			_:
				await _casual(plan == "casual-decline")
		finish()

	## The Lists, then the queue page for [param mode], signed in.
	func _to_queue(mode: String) -> bool:
		if not (top() is QueuePage and (top() as QueuePage).mode == mode):
			boot().open_page("lists")
			boot().open_page(mode)
		if not await until(func() -> bool: return Online.link == Online.Link.ONLINE or Online.link == Online.Link.FAILED,
				"signed in and connected", 200.0):
			return false
		if not check(Online.link == Online.Link.ONLINE, "on the %s page, online (%s)" % [mode, Online.link_error]):
			return false
		await until(func() -> bool: return queue_page() != null and queue_page().row_named("Find") != null, "FIND A JOUST", 10.0)
		return true

	func _find(mode: String) -> bool:
		if not await _to_queue(mode):
			return false
		queue_page().find()
		return await until(func() -> bool: return Online.is_queued(mode), "queued for %s" % mode, 10.0)

	## The prompt came; accept it (or decline it), and say how it read.
	func _answer(accept: bool) -> bool:
		if not await until(func() -> bool: return found_page() != null, "the accept prompt", 180.0):
			return false
		_prompts += 1
		var page := found_page()
		print("QUEUE %s prompt %d: %s, %s left" % [me, _prompts, Online.prompt.get("mode", "?"), Online.prompt_left()])
		check(Online.prompt_left() >= 12 and Online.prompt_left() <= 15, "a 15 s prompt (%d s left)" % Online.prompt_left())
		if accept:
			page.accept()
		else:
			page.decline()
		return true

	## Ride a matchmade match to its Reckoning.
	func _ride(mode: String) -> ResultsPage:
		if not await until(matchmade, "on the %s server" % mode, 240.0):
			return null
		check(room().mode == mode, "a %s room (%s)" % [mode, room().mode])
		check(Online.riding == mode, "Discord's mode is %s" % mode)
		var seen := _last_digest
		if not await until(func() -> bool: return results() != null and not room().results.is_empty() \
				and Room.results_digest(room().results) != seen, "the Reckoning", 600.0):
			return null
		_last_digest = Room.results_digest(room().results)
		var data := room().results
		print("QUEUE %s results=%s score=%s match=%s" % [me, Room.results_digest(data), JSON.stringify(data.get("score")),
			data.get("service_match", "")])
		check(String(data.get("service_match", "")) != "", "the results name the service's match")
		return results()

	func _casual(decline_first: bool) -> void:
		if not await _find("casual"):
			return
		if decline_first:
			if not await _answer(false):
				return
			await until(func() -> bool: return _said.has("Removed from queue."), "Removed from queue.", 10.0)
			check(not Online.is_queued(), "out of the queue after declining")
			if not await _find("casual"):
				return
		else:
			# The other declines the first prompt: back at the front, said so.
			if not await _answer(true):
				return
			await until(func() -> bool: return _said.has("Opponent didn't accept. Back in queue."), "the requeue line", 30.0)
			check(Online.is_queued("casual"), "back in the casual queue")
		if not await _answer(true):
			return
		var page := await _ride("casual")
		if page == null:
			return
		var rematch := _action(page, "Rematch")
		if not check(rematch != null and _action(page, "Requeue") != null and _action(page, "ToLists") != null,
				"REQUEUE, REMATCH and BACK TO THE LISTS"):
			return
		await until(func() -> bool: return room().rematch_open, "REMATCH lit", 15.0)
		rematch.pressed.emit()
		var first := String(room().results.get("service_match", ""))
		if not await until(func() -> bool: return riding(), "the rematch riding", 60.0):
			return
		page = await _ride("casual")
		if page == null:
			return
		var second := String(room().results.get("service_match", ""))
		check(second == "%s-2" % first, "the rematch is leg 2 of %s (%s)" % [first, second])
		page.to_lists.emit()
		await until(func() -> bool: return boot() != null and top() != null and String(top().key) == "lists",
			"back on The Lists", 60.0)

	func _ranked() -> void:
		if not await _find("ranked"):
			return
		var label := String(Online.me.get("label", ""))
		print("QUEUE %s standing before: %s" % [me, label])
		if both:
			boot().open_page("casual")
			if not await until(func() -> bool: return queue_page() != null and queue_page().mode == "casual" \
					and queue_page().row_named("Find") != null, "the casual page", 15.0):
				return
			queue_page().find()
			await until(func() -> bool: return Online.queued.size() == 2, "in both queues", 10.0)
			check(Online.queue_line().begins_with("In the casual and ranked queues"),
				"Discord: %s" % Online.queue_line())
			check(Online.banner.line() == "" or Online.banner.line().begins_with("Casual + Ranked"), "the banner: %s" % Online.banner.line())
		if not await _answer(true):
			return
		check(String(Online.prompt.get("mode", "")) == "ranked" or Online.riding == "ranked", "ranked pairs first")
		var page := await _ride("ranked")
		if page == null:
			return
		check(_action(page, "Rematch") == null, "no REMATCH in ranked")
		await until(func() -> bool:
			var l := _rating_label(page)
			return l != null and l.text != "" and l.text != Lines.line("online", "rating_wait"), "the rating line", 120.0)
		var l := _rating_label(page)
		print("QUEUE %s rating line: %s" % [me, l.text if l != null else "?"])
		check(l != null and (l.text.begins_with("Placement ") or l.text.ends_with("↑") or l.text.ends_with("↓")
			or l.text.begins_with("Placed") or l.text.begins_with("Promoted")), "a rating line under the score")
		page.requeue.emit()
		if not await until(func() -> bool: return boot() != null and queue_page() != null and queue_page().mode == "ranked",
				"back on the ranked page", 60.0):
			return
		await until(func() -> bool: return Online.is_queued("ranked"), "requeued for ranked", 60.0)
		print("QUEUE %s standing after: %s" % [me, Online.me.get("label", "")])
		Online.cancel()
		await until(func() -> bool: return not Online.is_queued(), "out of the queue", 10.0)

	func _interrupt() -> void:
		if not await _find(queue_mode):
			return
		# A local match while the queue runs in the background: the yard's moving target.
		boot().stack().clear()
		boot().launch({"mode": "practice", "practice": true, "closed": true,
			"rules": MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, MatchRules.STANDARD_ROUNDS, 99, 1, "mobile", false, true).in_private(),
			"devices": [MenuMemory.menu_device]})
		if not await until(func() -> bool: return arena() != null and sim() != null and not matchmade(), "a local match", 60.0):
			return
		check(Online.is_queued(queue_mode), "still queued during the local match")
		await wait(2.0)
		check(Online.banner.line().begins_with(queue_mode.capitalize()), "the banner over the match: %s" % Online.banner.line())
		if not await until(func() -> bool: return found_page() != null, "the prompt over the match", 240.0):
			return
		check(arena().pause_menu().visible, "the pause menu opened first")
		if not await _answer(true):
			return
		var page := await _ride(queue_mode)
		if page == null:
			return
		page.to_lists.emit()
		await until(func() -> bool: return boot() != null and top() != null and String(top().key) == "lists",
			"back on The Lists", 60.0)

	## Queue, accept, ride, back to The Lists.
	func _plain() -> void:
		if not await _find(queue_mode):
			return
		if not await _answer(true):
			return
		var page := await _ride(queue_mode)
		if page == null:
			return
		page.to_lists.emit()
		await until(func() -> bool: return boot() != null and top() != null and String(top().key) == "lists",
			"back on The Lists", 60.0)

	## Queue and wait, alone, until an admin's ban takes the line away.
	func _wait_banned() -> void:
		if not await _find(queue_mode):
			return
		if not await until(func() -> bool: return Online.link == Online.Link.FAILED, "the ban", 180.0):
			return
		print("QUEUE %s heard-closed: %s" % [me, Online.link_error])
		check(not Online.is_queued(), "out of the queue")
		check(queue_page() != null and queue_page().row_named("Find") == null, "the page offers no FIND A JOUST")

	## Both accept; once seated in the Pavilion, leave by its own LEAVE and say what happens next.
	func _pavilion_leave() -> void:
		if not await _find(queue_mode):
			return
		if not await _answer(true):
			return
		if not await until(func() -> bool: return matchmade() and room().phase == Room.Phase.OPEN \
				and sim() != null and not sim().local_riders.is_empty(), "seated in the Pavilion", 240.0):
			return
		await wait(2.0)
		print("QUEUE %s leaves the Pavilion" % me)
		# As a player does: the Pavilion's own Leave button, then LEAVE on its question. The button
		# once closed only the page and left the player on the server (v0.26.1).
		var page := screen().page
		page.back_button.pressed.emit()
		await wait(0.5)
		var confirm := screen().stack.top() as ConfirmPage
		if not check(confirm != null, "the Leave button asks first"):
			return
		print("QUEUE %s asked: %s / %s" % [me, confirm.title, confirm.detail])
		confirm.confirmed.emit()
		for i in 40:
			await wait(1.5)
			var where := "boot" if boot() != null else ("arena" if arena() != null else str(get_tree().current_scene))
			var detail := ""
			if boot() != null and top() != null:
				detail = "top=%s" % top().key
			elif arena() != null:
				detail = "room=%s matchmade=%s riders=%d net_up=%s riding=%s" % [
					room().phase if room() != null else -1, room().matchmade if room() != null else false,
					sim().local_riders.size() if sim() != null else -1, NetClock.is_up, Online.riding]
			print("QUEUE %s after leaving, t=%.1f: %s %s" % [me, (i + 1) * 1.5, where, detail])
		check(boot() != null, "back on the menus after leaving")

	## Accept, wait until both have, then DECLINE while the server is being prepared.
	func _decline_late() -> void:
		if not await _find(queue_mode):
			return
		if not await _answer(true):
			return
		await until(func() -> bool: return not Online.prompt.is_empty() and int(Online.prompt.get("count", 0)) >= 2,
			"both accepted", 30.0)
		print("QUEUE %s declines after both accepted: %s" % [me, Online.prompt])
		var page := found_page()
		if page != null:
			page.decline()
		for i in 40:
			await wait(1.5)
			var where := "boot" if boot() != null else ("arena" if arena() != null else "?")
			var detail := ""
			if boot() != null and top() != null:
				detail = "top=%s queued=%s prompt=%s" % [top().key, Online.queued, Online.prompt]
			elif arena() != null:
				detail = "room=%s matchmade=%s riders=%d net_up=%s rules=%s" % [room().phase if room() != null else -1,
					room().matchmade if room() != null else false, sim().local_riders.size() if sim() != null else -1,
					NetClock.is_up, sim().rules.describe() if sim() != null else "?"]
			print("QUEUE %s t=%.1f: %s %s" % [me, (i + 1) * 1.5, where, detail])

	## Queue, accept, and stay put, printing what the room does, for a minute and a half.
	func _stay() -> void:
		if not await _find(queue_mode):
			return
		if not await _answer(true):
			return
		if not await until(matchmade, "on the server", 240.0):
			return
		for i in 60:
			await wait(1.5)
			var s := sim()
			print("QUEUE %s t=%.1f room=%s riders=%d ammo=%s chat=%s" % [me, (i + 1) * 1.5,
				room().phase if room() != null else -1, s.local_riders.size() if s != null else -1,
				s.local_riders[0].ammo if s != null and not s.local_riders.is_empty() and "ammo" in s.local_riders[0] else "?",
				room().chat.back().text if room() != null and not room().chat.is_empty() else ""])

	# --- 2v2 (M28) ---

	## The 2v2's queue name on this page.
	func q2() -> String:
		return Online.queue_of(queue_mode, 2)

	## The prompt's word on a 2v2: the seat, and who rides beside. Then accept.
	func _answer2(seat: String) -> bool:
		if not await until(func() -> bool: return found_page() != null, "the accept prompt", 300.0):
			return false
		_prompts += 1
		var p := Online.prompt
		print("QUEUE %s prompt %d: %s %dv%d, seat %s, with %s, %d to accept" % [me, _prompts, p.get("mode", "?"),
			int(p.get("team", 1)), int(p.get("team", 1)), p.get("seat", "?"), p.get("partner", "?"), int(p.get("of", 0))])
		check(int(p.get("team", 1)) == 2, "a 2v2 found")
		if seat != "":
			check(String(p.get("seat", "")) == seat, "riding %s, as asked (%s)" % [seat, p.get("seat", "")])
		var mode_line := found_page().find_child("Mode", true, false) as Label
		check(mode_line != null and mode_line.text.ends_with("2v2"), "the prompt says 2v2 (%s)" % (mode_line.text if mode_line != null else "?"))
		found_page().accept()
		return true

	## A 2v2 ridden to its Reckoning: two horses of two, this machine's riders where the table said.
	func _ride2(seat: String, players := 1) -> ResultsPage:
		if not await until(matchmade, "on the %s server" % queue_mode, 300.0):
			return null
		if not await until(func() -> bool: return sim() != null and sim().local_riders.size() >= players, "seated", 60.0):
			return null
		check(sim().rules.team_size == 2, "a 2v2 server (team size %d)" % sim().rules.team_size)
		check(Online.match_line("").begins_with("Ranked 2v2" if queue_mode == "ranked" else "Casual 2v2"),
			"Discord: %s" % Online.match_line(""))
		var r := sim().local_riders[0]
		var want := Hitboxes.SEAT_SECOND if seat == "second" else Hitboxes.SEAT_PRIMARY
		check(r.seat == want, "in the %s's chair (%s)" % [Hitboxes.seat_name(want), Hitboxes.seat_name(r.seat)])
		if players == 2:
			check(sim().local_riders.size() == 2 and sim().local_riders[1].lane == r.lane,
				"the couch pair on one horse (%d riders)" % sim().local_riders.size())
		var bots := []
		for t: int in sim().rules.chair_bots:
			bots.append("%s:%s" % [t, sim().rules.chair_bots[t]])
		print("QUEUE %s seats: %s · knights %s" % [me, sim().seats.describe(), ", ".join(bots)])
		return await _ride(queue_mode)

	## The rating line, read and printed: a placement or a tier, or the stayer's spared loss.
	func _rating2(page: ResultsPage) -> void:
		if queue_mode != "ranked":
			return
		await until(func() -> bool:
			var l := _rating_label(page)
			return l != null and l.text != "" and l.text != Lines.line("online", "rating_wait"), "the rating line", 120.0)
		var l := _rating_label(page)
		print("QUEUE %s rating line: %s" % [me, l.text if l != null else "?"])
		check(l != null and l.text != "", "a rating line under the score")

	func _home(page: ResultsPage) -> void:
		page.to_lists.emit()
		await until(func() -> bool: return boot() != null and top() != null and String(top().key) == "lists",
			"back on The Lists", 60.0)

	func _duo_lead() -> void:
		if not await _to_queue(queue_mode):
			return
		queue_page().pick_size(2)
		await until(func() -> bool: return queue_page() != null and queue_page().row_named("InvitePartner") != null, "INVITE A PARTNER", 10.0)
		(queue_page().row_named("InvitePartner") as Button).pressed.emit()
		if not await until(func() -> bool: return String(Online.party.get("code", "")) != "", "a party code", 20.0):
			return
		var code := String(Online.party.code)
		print("QUEUE %s party=%s" % [me, code])
		# Steam's friends, with the code to send (the stand-in has none to list): looked at, then closed.
		await until(func() -> bool: return top() is FriendsPage, "the friends page", 10.0)
		check(top() is FriendsPage, "INVITE A PARTNER opens Steam's friends")
		if top() is FriendsPage:
			top().back()
		var f := FileAccess.open(code_file, FileAccess.WRITE)
		f.store_string(code)
		f.close()
		if not await until(func() -> bool: return Online.in_party(), "a partner in the party", 240.0):
			return
		print("QUEUE %s partner=%s" % [me, Online.party_partner().get("name", "?")])
		check(Online.party_seat() == "primary", "the leader rides primary")
		await until(func() -> bool: return queue_page() != null and queue_page().row_named("Swap") != null, "SWAP", 10.0)
		check(queue_page().row_named("Swap") != null and queue_page().row_named("Size") == null, "SWAP, and no Size to pick")
		await wait(1.0)
		queue_page().find()
		if not await until(func() -> bool: return Online.is_queued(q2()), "queued for %s" % q2(), 10.0):
			return
		check(Online.queue_line().begins_with("In the 2v2 queue"), "Discord: %s" % Online.queue_line())
		if not await _answer2("primary"):
			return
		var page := await _ride2("primary")
		if page == null:
			return
		await _rating2(page)
		await _home(page)

	func _duo_join() -> void:
		if not await _to_queue(queue_mode):
			return
		queue_page().pick_size(2)
		if not await until(func() -> bool: return FileAccess.file_exists(code_file) and FileAccess.get_file_as_string(code_file) != "",
				"the leader's party code", 120.0):
			return
		var code := FileAccess.get_file_as_string(code_file).strip_edges()
		await until(func() -> bool: return queue_page() != null and queue_page().row_named("PartyCodeGo") != null, "JOIN BY CODE", 10.0)
		queue_page().join_party(code)
		if not await until(func() -> bool: return Online.in_party(), "in the party by %s" % code, 30.0):
			return
		check(Online.party_seat() == "second", "the one who joined rides second")
		# The leader queues for both.
		if not await until(func() -> bool: return Online.is_queued(q2()) or not Online.prompt.is_empty(), "queued by the leader", 120.0):
			return
		if not await _answer2("second"):
			return
		var page := await _ride2("second")
		if page == null:
			return
		await _rating2(page)
		await _home(page)

	func _solo2() -> void:
		if not await _to_queue(queue_mode):
			return
		queue_page().pick_size(2)
		Online.role = role
		await until(func() -> bool: return queue_page() != null and queue_page().row_named("Role") != null, "the Seat row", 10.0)
		check(queue_page().row_named("Role") != null, "a solo picks a seat")
		queue_page().find()
		if not await until(func() -> bool: return Online.is_queued(q2()), "queued for %s" % q2(), 10.0):
			return
		if knight:
			# A line, not a row: found as a child, since row_named looks only at what takes focus.
			await until(func() -> bool:
				var k := queue_page().find_child("Knight", true, false) as Label if queue_page() != null else null
				return k != null and k.text.begins_with("No partner yet. A knight rides second in"), "the knight's countdown", 20.0)
			var k := queue_page().find_child("Knight", true, false) as Label if queue_page() != null else null
			print("QUEUE %s knight line: %s" % [me, k.text if k != null else "?"])
		var seat := role if role != "either" else ""
		if not await _answer2(seat):
			return
		var waited := Online.waited()
		if knight:
			check(String(Online.prompt.get("partner", "")) == "a knight", "a knight rides second (%s)" % Online.prompt.get("partner", ""))
			print("QUEUE %s found after a wait" % me)
		var riding_seat := String(Online.prompt.get("seat", "primary"))
		var page := await _ride2(riding_seat)
		if page == null:
			return
		if knight:
			var lane := sim().local_riders[0].lane if sim() != null and not sim().local_riders.is_empty() else -1
			var other := Hitboxes.target_id(lane, Hitboxes.SEAT_SECOND if riding_seat == "primary" else Hitboxes.SEAT_PRIMARY)
			check(sim() != null and sim().rules.chair_bots.has(other), "the knight in the chair beside (%s)" % [waited])
		await _rating2(page)
		await _home(page)

	func _couch() -> void:
		if not await _to_queue("casual"):
			return
		queue_page().pick_size(2)
		await wait(0.5)
		# No pad here to press A on: the roster keeps the stand-in seated rather than freeing it.
		DeviceRoster.keep_unplugged = true
		queue_page().seat_couch([MenuMemory.menu_device, {"kind": InputDevice.Kind.PAD, "pad": 7}])
		check(queue_page().team() == 2, "a couch pair rides 2v2")
		await until(func() -> bool: return queue_page() != null and queue_page().row_named("Find") != null, "FIND A JOUST", 10.0)
		queue_page().find()
		if not await until(func() -> bool: return Online.is_queued("casual_2v2"), "queued for casual_2v2", 10.0):
			return
		print("QUEUE %s couch=%s" % [me, Online.couch.get("name", "?")])
		check(not Online.couch.is_empty() and (Online.couch.get("devices", []) as Array).size() == 2, "the couch's two devices kept")
		if not await _answer2("pair"):
			return
		check(String(Online.prompt.get("partner", "")) == String(Online.couch.get("name", "")),
			"the prompt names the couch's second (%s)" % Online.prompt.get("partner", ""))
		var page := await _ride2("primary", 2)
		if page == null:
			return
		await _home(page)

	func _action(page: ResultsPage, id: String) -> Button:
		return page.find_child(id, true, false) as Button

	func _rating_label(page: ResultsPage) -> Label:
		return page.find_child("Rating", true, false) as Label if is_instance_valid(page) else null
