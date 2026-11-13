extends MenuPage
class_name ConfirmPage
## A second press before something that cannot be taken back (M14, docs/UI_FLOW.md §4.7): the
## title is the question, the safe answer comes first and has the focus, and cancel is the safe
## answer too. Ported from nOSS (game/ui/page/confirm_page.gd).

signal confirmed

var no_text := "Keep going"
var yes_text := "Yes"
## A line under the question.
var detail := ""


func _init() -> void:
	back_text = ""


func _build() -> void:
	if detail:
		add_text(detail, &"Strong")
	var no := UiKit.button(no_text, func() -> void: closed.emit())
	no.name = "No"
	add_row(no)
	var yes := UiKit.button(yes_text, func() -> void: confirmed.emit())
	yes.name = "Yes"
	add_row(yes)
