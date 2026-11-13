extends SceneTree
## The native half of Discord Rich Presence (v0.13.6), headless.
##
##   tools/godot.sh --headless -s res://tools/discord_check.gd
##
## What it can answer without a Discord app on the other end: the extension loaded, every
## symbol the presence path calls was found in Discord's library, a client can be made for this
## game's application id and torn down again, and the game's own autoload stayed off because the
## run is headless.
##
## What it deliberately does not do is publish anything. set_presence is never called, so a
## check run can never put a status on the profile of whoever is logged into Discord here. Whether
## Discord takes the status is the one question left, and the game logs the answer itself:
## "Discord status: shown".
##
## Prints DISCORD PASS, DISCORD SKIP (nothing built to check) or DISCORD FAIL lines.

const NATIVE := &"QsjDiscord"

var _done := false
var _problems := 0


func _process(_delta: float) -> bool:
	if _done:
		return true
	# Deferred to the first frame so the autoloads exist.
	_done = true
	_run()
	quit(1 if _problems else 0)
	return false


func _run() -> void:
	var discord := root.get_node_or_null("Discord")
	if discord == null:
		_fail("the Discord autoload is not registered")
		return
	# Headless is exactly the case the autoload stands down for.
	if discord.get("_running"):
		_fail("the autoload started on a headless run")
	else:
		print("DISCORD ok: the autoload stayed off on a headless run")

	if not ClassDB.class_exists(NATIVE):
		print("DISCORD SKIP: qsj_native is not built (tools/setup_native.sh), so presence is off")
		return
	print("DISCORD ok: QsjDiscord is registered")

	var app_id: int = discord.get("APP_ID")
	var started := bool(ClassDB.class_call_static(NATIVE, &"start", app_id))
	if not started:
		var error := String(ClassDB.class_call_static(NATIVE, &"get_error"))
		if error == "Discord library not found":
			# The extension loads without it by design; a checkout without the SDK is not broken.
			print("DISCORD SKIP: Discord's library is not in native/bin, so presence is off")
		else:
			# Found but wrong: a symbol is missing, which is an SDK this code was not written for.
			_fail("start failed: %s" % error)
		return
	var library := String(ClassDB.class_call_static(NATIVE, &"library_path"))
	print("DISCORD ok: client made from %s" % library.get_file())
	if not bool(ClassDB.class_call_static(NATIVE, &"is_running")):
		_fail("started, but is_running says otherwise")
	# A turn of the SDK's loop with nothing asked of it, which must neither crash nor answer.
	ClassDB.class_call_static(NATIVE, &"poll")
	if not String(ClassDB.class_call_static(NATIVE, &"last_result")).is_empty():
		_fail("Discord answered a presence nobody sent")
	ClassDB.class_call_static(NATIVE, &"stop")
	if bool(ClassDB.class_call_static(NATIVE, &"is_running")):
		_fail("still running after stop")
	else:
		print("DISCORD ok: stopped cleanly")
	if _problems == 0:
		print("DISCORD PASS")


func _fail(why: String) -> void:
	_problems += 1
	print("DISCORD FAIL: %s" % why)
