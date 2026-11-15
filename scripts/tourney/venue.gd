extends RefCounted
class_name Venue
## The tourney's name (M20): "The County Tourney at Resp4wn-on-Wye".
##
## [b]Full mashup, like the knights[/b] (decided at Start M20): a leet or gamer word in an English
## place-name shape. The grade is the event's name. The word tables are drafts in lines.json
## ("venues"), like every other joke line, so they can be reworded without touching code - which
## also means a reworded table renames a venue, and nothing else: the draw never reads a name.


## The place, from the tourney's own generator: "Resp4wn-on-Wye".
static func place_for(t: Tourney) -> String:
	var rng := t.rng_for("venue_name")
	var words := Lines.list("venues.words")
	var shapes := Lines.list("venues.shapes")
	if words.is_empty() or shapes.is_empty():
		return "Ashvale"
	var word := words[rng.randi_range(0, words.size() - 1)]
	var shape := shapes[rng.randi_range(0, shapes.size() - 1)]
	return shape % word if shape.contains("%s") else "%s %s" % [word, shape]


## "The County Tourney at Resp4wn-on-Wye".
static func name_for(t: Tourney) -> String:
	return Lines.line("tourney", "venue", "The %s at %s") % [
		TourneyConfig.grade_name(t.config.grade), place_for(t)]
