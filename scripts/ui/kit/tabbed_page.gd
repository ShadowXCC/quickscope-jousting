extends MenuPage
class_name TabbedPage
## A page in tabs (M14, docs/UI_FLOW.md §2.4, §4.6): a TabRow under the title, the current tab's
## rows in the body, and a help line over the prompt bar with the focused row's description.
## Each tab with settings ends in "Reset to defaults", which asks first. Ported from nOSS.
##
## Subclasses set `tabs` and build one tab at a time in _build_tab(); show_tab() builds it again.

var tabs: PackedStringArray = []
var tab := 0
var tab_row: TabRow
var help: Label


func _init() -> void:
	prompts = [["tabs", "Tabs"]]


func _build() -> void:
	tab_row = TabRow.new(tabs)
	tab_row.current = tab
	tab_row.changed.connect(func(i: int, on_row: bool) -> void: show_tab(i, "" if on_row else "first"))
	add_header(tab_row)
	help = UiKit.label("", &"Crumb")
	help.name = "Help"
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.max_lines_visible = 2
	add_footer(help)
	_fill()


## Builds tab `i`'s rows and focuses: its first row ("first"), the row named `focus`, or the
## tab's own button ("").
func show_tab(i: int, focus := "first") -> void:
	tab = clampi(i, 0, tabs.size() - 1)
	tab_row.select(tab)
	rebuild_rows(_fill, func() -> Control:
		if focus.is_empty():
			return tab_row.button()
		if focus != "first":
			var named := row_named(focus)
			if named:
				return named
		return _first_row())
	scroll().scroll_vertical = 0


func tab_name() -> String:
	return tabs[tab] if tab < tabs.size() else ""


## Fills the body with tab `name`'s rows.
func _build_tab(_name: String) -> void:
	pass


func _can_reset(_name: String) -> bool:
	return true


func _reset(_name: String) -> void:
	pass


func chain(focus_now := true) -> void:
	var list: Array = [tab_row.button()] if tab_row and tab_row.button() else []
	list.append_array(_rows)
	if back_button:
		list.append(back_button)
	UiKit.chain_focus(list, false)
	if tab_row:
		tab_row.link()
	var first := _first_row()
	if focus_now and first:
		UiKit.focus_later(first)


func focus_first() -> void:
	var first := _first_row()
	if first:
		first.grab_focus()


func _fill() -> void:
	var which := tab_name()
	_build_tab(which)
	if _can_reset(which):
		var reset := UiKit.button("Reset to defaults", _ask_reset, "%s back to how they shipped" % which)
		reset.name = "Reset"
		add_row(reset)


func _first_row() -> Control:
	for c: Control in _rows:
		var t := UiKit.focus_target(c)
		if t and t.is_visible_in_tree():
			return t
	return back_button if back_button and back_button.is_visible_in_tree() else null


func _ask_reset() -> void:
	var which := tab_name()
	var confirm := ConfirmPage.new()
	confirm.title = "Reset %s?" % which
	confirm.crumbs = crumbs + PackedStringArray(["Reset %s" % which])
	confirm.no_text = "Keep them"
	confirm.yes_text = "Reset"
	confirm.confirmed.connect(func() -> void:
		_reset(which)
		confirm.closed.emit()
		show_tab(tab, "Reset"))
	open_over(confirm)


func _focused(c: Control) -> void:
	if help == null:
		return
	help.text = String(c.tooltip_text) if c and is_ancestor_of(c) else ""
