extends Node
class_name CamoDresser
## Puts the published paint on the meshes (M8).
##
## [b]A node of its own, because it is the only thing that can see both a chair
## and the horse under it.[/b] A rifle camo belongs to whoever is carrying the
## rifle, so it goes to that chair's own [RiderView]. A horse camo belongs to a
## chair too, but the horse does not: two riders share one animal, so somebody
## has to choose. The rule is written in [method MountView.paint] and applied
## here.
##
## [b]Separate from the arena so the check can exercise the same code.[/b] The
## net harnesses in [code]tests/net/[/code] drive a [MatchSim] without the arena
## scene around it - which is what makes them cheap - and M8's done-when is that
## camos reach the horse and the rifle. A rule that only ran inside
## [code]tournament_grounds.gd[/code] would be a rule the check could only
## reimplement, and a reimplemented rule is the one thing a check must not do.
##
## Client-side and cosmetic throughout. Nothing here is authoritative.

## target id -> the [Loadout] last painted on it. What the armory check reads.
var painted := {}

var _sim: MatchSim


func attach(sim: MatchSim) -> void:
	_sim = sim
	sim.loadouts_published.connect(_on_loadouts_published)
	# Whatever has already been published, for a dresser attached after the
	# first table went out.
	if not sim.loadouts.is_empty():
		_on_loadouts_published(sim.loadouts)


func _on_loadouts_published(_table: Dictionary) -> void:
	if _sim == null:
		return
	for target: int in SeatTable.TARGETS:
		var rider := _sim.rider_for_target(target)
		if rider == null:
			continue
		var worn := _sim.loadout_of(target)
		var view := rider.get_node_or_null("Visual") as RiderView
		if view != null:
			view.paint(worn)
			painted[target] = worn
	for lane: int in [RailsPath.LANE_A, RailsPath.LANE_B]:
		var mount: Mount = _sim.mounts.get(lane)
		if mount == null:
			continue
		var dress := mount.get_node_or_null("Visual") as MountView
		if dress != null:
			# The primary's choice. See MountView.paint for why it is that chair
			# and not the second's.
			dress.paint(_sim.loadout_of(Hitboxes.target_id(lane, 0)))
			# And the banner's device (M19): the primary's knight's, if a knight is in that chair.
			dress.blazon(device_of(_sim, Hitboxes.target_id(lane, 0)))


## The device a chair's banner carries (M19): its knight's, or none for a person or a plain bot.
static func device_of(sim: MatchSim, target: int) -> int:
	if sim == null or sim.rules == null or sim.seats.peer_of(target) != MatchSim.BOT_PEER_ID:
		return Heraldry.NONE
	var k := sim.rules.knight_for(target)
	return k.device if k != null else Heraldry.NONE
