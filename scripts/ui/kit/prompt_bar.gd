extends HBoxContainer
class_name PromptBar
## What the buttons do on a page (M14, docs/UI_FLOW.md §1, §2.4): each entry the glyphs of its
## inputs, then its label, for the last device anybody touched (Glyphs.last_family). Confirm and
## cancel are always there; on a spinner or a slider "Change" joins them, and on a text field
## confirm reads "Type". Ported from nOSS (game/ui/page/prompt_bar.gd).

## Entries besides those: [what, label], `what` a key of Glyphs.WINDOW ("tabs").
var extra: Array = []
## Cancel's label ("Back"; "Rage quit" on the main menu).
var cancel_label := "Back"

var _shown := ""


func _init() -> void:
	name = "PromptBar"
	alignment = BoxContainer.ALIGNMENT_END
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(_delta: float) -> void:
	if not is_visible_in_tree():
		return
	var list := entries()
	var key := "%s|%s|%d" % [Glyphs.last_family, list, UiKit.frame_scale()]
	if key != _shown:
		_shown = key
		_rebuild(list, Glyphs.last_family)


## What the bar shows for the focus now: [[what, label]].
func entries() -> Array:
	var focus := UiKit.focus_owner(self) if is_inside_tree() else null
	var out := [["confirm", "Type" if focus is LineEdit else "Select"]]
	if focus and (focus.has_meta(&"spinner") or focus is Range):
		out.append(["change", "Change"])
	out.append_array(extra)
	if cancel_label != "":
		out.append(["cancel", cancel_label])
	return out


func _rebuild(list: Array, family: String) -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()
	add_theme_constant_override(&"separation", 10 * UiKit.frame_scale())
	for entry: Array in list:
		var ids := Glyphs.inputs(String(entry[0]), family)
		if ids.is_empty():
			continue
		var group := HBoxContainer.new()
		group.name = String(entry[0]).capitalize()
		group.mouse_filter = Control.MOUSE_FILTER_IGNORE
		group.add_theme_constant_override(&"separation", 2 * UiKit.frame_scale())
		for id in ids:
			var icon := Glyphs.icon(family, id)
			icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			group.add_child(icon)
		var l := UiKit.label(String(entry[1]), &"Note")
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		group.add_child(l)
		add_child(group)
