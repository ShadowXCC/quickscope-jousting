extends MenuPage
class_name KnightBrowserPage
## The knight browser (M19): CHOOSE KNIGHT on the bot pick, and a room host's pick for a chair.
## THE ROLL in the Armory lists the same rows ([method add_knight_rows]).
##
## Weakest tier first and by name within it. Focusing a knight stands it on the showcase; pressing
## one picks it. [b]Only knights already met are listed here[/b] (decided at Start M19: "hidden
## until met"), so picking one by name is settling a rivalry rather than browsing a catalogue.

var profile: Profile
## Called with the [Knight] pressed.
var on_pick := Callable()
## List only knights [member profile] has met.
var only_met := true
var showcase: ArmoryShowcase


func _build() -> void:
	showcase = ArmoryShowcase.new()
	set_pane(showcase)
	var listed := add_knight_rows(self, profile, only_met, func(k: Knight) -> void:
		if on_pick.is_valid():
			on_pick.call(k))
	if listed == 0:
		var none := add_text(Lines.line("misc", "none_met", "No knights met yet."), &"Strong")
		none.name = "NoneMet"


## Add a row per knight to [param page], weakest tier first, with a heading per tier. Returns how
## many it listed.
static func add_knight_rows(page: MenuPage, p: Profile, met_only: bool, pick: Callable) -> int:
	var listed := 0
	var heading := -1
	for k: Knight in Roster.by_tier():
		var met := p != null and p.has_met(k.id)
		if met_only and not met:
			continue
		if k.tier != heading:
			heading = k.tier
			var h := page.add_heading(Knight.tier_word(k.tier))
			h.name = "Tier_%s" % k.tier_key()
		page.add_row(KnightCard.button(k, met, pick.bind(k) if met or not met_only else Callable()))
		listed += 1
	return listed


func _focused(c: Control) -> void:
	if showcase == null or c == null or not c.has_meta(&"knight"):
		return
	var k := Roster.knight(String(c.get_meta(&"knight")))
	if k != null:
		showcase.show_knight(k, profile != null and profile.has_met(k.id))
