extends MenuPage
class_name FriendsPage
## INVITE A FRIEND (M23, docs/UI_FLOW.md §4.3): the Steam friends who are online, in the game's own
## look, one press each to send a Steam invite to the room's lobby.
##
## [b]Both this and Steam's overlay (decided at Start M23).[/b] Steam's invite dialog only opens
## where Steam's overlay is drawing over the game - on Linux, only when Steam launched it - so the
## list here works however the game was started, and is walked by pad like every other page. The
## overlay's button sits under the list when the overlay is up.
##
## Friends playing app 480 come first: until the game has its own App ID, that is the closest
## thing to "playing Quickscope Jousting" Steam can say.

## A friend was invited, for the checks.
signal invite_sent(friend: int)

## Friends listed, for the checks: [{"id", "name", "playing"}].
var listed: Array = []
## How an invite is sent, (friend) -> bool; the room's lobby when unset. A Grand Tourney lobby (M27)
## sends Steam's game invite with its code instead.
var invite_with := Callable()


func _init() -> void:
	back_text = "Back"


func _build() -> void:
	listed = SteamLink.friends()
	if listed.is_empty():
		add_text(Lines.line("steam", "no_friends", "No friends online."), &"Strong")
	for i in listed.size():
		var f: Dictionary = listed[i]
		var text := String(f.name)
		if bool(f.playing):
			text += " · %s" % Lines.line("steam", "playing", "playing")
		var b := UiKit.button(text, _invite.bind(int(f.id), String(f.name)), "Send a Steam invite")
		b.name = "Friend%d" % i
		add_row(b)
	if SteamLink.overlay_up() and not invite_with.is_valid():
		var labels := Lines.label("steam_overlay")
		var o := UiKit.button(labels[0], SteamLink.overlay_invite, labels[1])
		o.name = "Overlay"
		add_action(o)


func _invite(friend: int, who: String) -> void:
	if (invite_with.call(friend) if invite_with.is_valid() else SteamLink.invite(friend)):
		say(Lines.line("steam", "invited", "Invited %s.") % who)
		invite_sent.emit(friend)
	else:
		say(Lines.line("steam", "invite_failed", "Steam would not send it."))
