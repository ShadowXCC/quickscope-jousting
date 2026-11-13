extends GdUnitTestSuite
## The results page's arithmetic (M15, docs/UI_FLOW.md §4.8): every chair's count, and the callouts.
##
## [b]The same credits as the save file, by construction.[/b] A tally asks
## [method StatsTracker.shooter_credits] what a shot was worth, so this suite pins the parts that
## are the tally's own: a shot counted once however many times it arrives, a refusal or a dummy
## worth nothing, a death landing on the victim's chair, and callouts that every peer derives the
## same way from the same numbers.

const A := 0  # lane A's primary
const B := 2  # lane B's primary

var _snap := 0.0
var _tally: MatchTally


func before_test() -> void:
	_snap = RifleTuning.new().snap_start_seconds()
	_tally = MatchTally.new()


## A host-resolved shot from [param shooter] at lane B's primary, a scoped torso kill unless told.
func _shot(shooter: int, overrides := {}) -> Dictionary:
	var shot := {"shooter": shooter, "requested": 100, "damage": Damage.OUTCOME_KILL,
		"zone": Hitboxes.ZONE_TORSO, "target": RailsPath.LANE_B, "seat": Hitboxes.SEAT_PRIMARY,
		"scope": _snap + 0.05, "reject": "", "dummy": -1}
	shot.merge(overrides, true)
	return shot


func test_a_kill_credits_the_shooter_and_kills_the_victim() -> void:
	_tally.record(_shot(A), _snap)
	assert_int(_tally.value(A, StatSheet.KILLS)).is_equal(1)
	assert_int(_tally.value(B, StatSheet.DEATHS)).is_equal(1)
	assert_int(_tally.value(A, &"shots")).is_equal(1)
	assert_int(_tally.value(A, StatSheet.NOSCOPES)).is_equal(0)


func test_a_headshot_from_the_hip_is_both() -> void:
	_tally.record(_shot(A, {"zone": Hitboxes.ZONE_HEAD, "scope": 0.0}), _snap)
	assert_int(_tally.value(A, StatSheet.HEADSHOTS)).is_equal(1)
	assert_int(_tally.value(A, StatSheet.NOSCOPES)).is_equal(1)


func test_a_horse_hit_is_a_horse_hit() -> void:
	_tally.record(_shot(A, {"damage": Damage.OUTCOME_HORSE}), _snap)
	assert_int(_tally.value(A, StatSheet.HORSE_HITS)).is_equal(1)
	assert_int(_tally.value(A, StatSheet.KILLS)).is_equal(0)
	assert_int(_tally.value(B, StatSheet.DEATHS)).is_equal(0)


## The shooter's prediction and the host's word both arrive as resolutions; one shot is one shot.
func test_a_shot_is_counted_once() -> void:
	_tally.record(_shot(A), _snap)
	_tally.record(_shot(A), _snap)
	assert_int(_tally.value(A, StatSheet.KILLS)).is_equal(1)
	assert_int(_tally.value(A, &"shots")).is_equal(1)
	_tally.record(_shot(A, {"requested": 101}), _snap)
	assert_int(_tally.value(A, StatSheet.KILLS)).is_equal(2)


func test_a_refusal_and_a_dummy_are_worth_nothing() -> void:
	_tally.record(_shot(A, {"reject": "too late"}), _snap)
	assert_int(_tally.value(A, &"shots")).is_equal(0)
	_tally.record(_shot(A, {"requested": 7, "dummy": 2}), _snap)
	assert_int(_tally.value(A, StatSheet.KILLS)).is_equal(0)
	assert_int(_tally.value(B, StatSheet.DEATHS)).is_equal(0)


func test_reset_starts_again() -> void:
	_tally.record(_shot(A), _snap)
	_tally.reset()
	assert_int(_tally.value(A, StatSheet.KILLS)).is_equal(0)
	_tally.record(_shot(A), _snap)
	assert_int(_tally.value(A, StatSheet.KILLS)).is_equal(1)


func test_the_wire_form_names_every_chair() -> void:
	_tally.record(_shot(A), _snap)
	var wire := _tally.to_dict()
	for target: int in SeatTable.TARGETS:
		assert_bool(wire.has(target)).is_true()
	assert_int(int(wire[A]["kills"])).is_equal(1)
	assert_int(int(wire[B]["deaths"])).is_equal(1)


## Only counts above nought earn a callout, only seated chairs are eligible, and a tie goes to the
## lower chair - so two peers with the same numbers name the same rider.
func test_callouts_are_stable() -> void:
	var rows := {A: {"kills": 2, "headshots": 0, "noscopes": 1, "horse_hits": 0, "deaths": 1, "shots": 5},
		B: {"kills": 2, "headshots": 1, "noscopes": 0, "horse_hits": 3, "deaths": 2, "shots": 4},
		1: {"kills": 9, "headshots": 9, "noscopes": 9, "horse_hits": 9, "deaths": 9, "shots": 9}}
	var out := MatchTally.callouts(rows, [A, B])
	assert_int(int(out["most_kills"])).is_equal(A)
	assert_int(int(out["most_heads"])).is_equal(B)
	assert_int(int(out["most_noscopes"])).is_equal(A)
	assert_int(int(out["horse_enemy"])).is_equal(B)
	assert_int(int(out["most_deaths"])).is_equal(B)
	assert_int(int(out["trigger_happy"])).is_equal(A)
	assert_bool(MatchTally.callouts({A: {"kills": 0}}, [A]).has("most_kills")).is_false()
