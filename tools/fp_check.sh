#!/usr/bin/env bash
# M29 fp check: first person, measured. The crosshair is the shot line.
#
# Seven sections, as docs/DESIGN.md's M29 row lists them:
#   1  at every scope blend from 0 to 1 the camera's centre ray is Rifle.line_for
#      with no cone - 1v1, both 2v2 seats, leaning, through the eased wheel
#   2  the view turns the frame the mouse moves, and a click fires along the aim
#      drawn, which the host resolves with zero divergence (shot_check DRAWN=1:
#      the simulated aim a degree off, the drawn one on the chest)
#   3  a pad rider is pulled at the hip and scoped, and a keyboard rider is not
#   4  the drawn arms sit on their capsules at the hip and shouldered, and a
#      rewound shot at a raised arm grazes
#   5  the second's plate rides its keys through +/-60, freezes under the glass,
#      and a bot second still covers
#   6  the eased wheel takes the same ticks and crosses at the half-turn, host
#      and client agreeing (round_check)
#   7  a version 3 settings.json migrates (mouse aim / 22) and the crosshair
#      editor's choices survive a restart
#
#   tools/fp_check.sh            # everything
#   QUICK=1 tools/fp_check.sh    # the unit sections only, no net pair
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
QUICK="${QUICK:-0}"
OUT="${OUT:-$(mktemp -d)}"
mkdir -p "$OUT"
fails=0
declare -A verdict

echo "== fp check: logs in $OUT"
tools/godot.sh --headless -s -d --remote-debug tcp://127.0.0.1:0 \
	res://addons/gdUnit4/bin/GdUnitCmdTool.gd \
	-a res://tests/client/fp_test.gd -a res://tests/sim/second_test.gd \
	-a res://tests/sim/bot_rider_test.gd -a res://tests/sim/game_settings_test.gd \
	--ignoreHeadlessMode -rd res://reports 2>&1 | sed 's/\x1b\[[0-9;]*m//g' >"$OUT/units.log"

# A test's verdict, by name: PASSED, FAILED, or MISSING if it never ran (a suite
# stops at its first failure, so a missing one is a failure too).
result() {
	local line
	line="$(grep -E "> $1 (PASSED|FAILED)" "$OUT/units.log" | tail -1)"
	if [[ "$line" == *PASSED* ]]; then echo PASSED
	elif [[ "$line" == *FAILED* ]]; then echo FAILED
	else echo MISSING; fi
}

section() {
	local n="$1"; shift
	local ok=1
	for t in "$@"; do
		local r; r="$(result "$t")"
		if [[ "$r" != PASSED ]]; then ok=0; echo "   §$n $t: $r"; fi
	done
	verdict[$n]=$([[ $ok == 1 ]] && echo PASS || echo FAIL)
}

section 1 test_the_crosshair_is_the_shot_line_at_every_blend \
	test_leaning_rolls_the_view_about_the_shot_line \
	test_the_crosshair_is_the_shot_line_in_both_2v2_seats \
	test_the_crosshair_is_the_shot_line_through_the_wheel
section 2 test_the_view_turns_the_frame_the_mouse_moves test_a_placed_rider_looks_forward_again
section 3 test_magnetism_pulls_a_pad_and_not_a_mouse
section 4 test_the_drawn_arms_sit_on_their_capsules \
	test_the_hands_are_on_the_grips_and_shouldered_at_the_eye \
	test_a_rewound_shot_at_a_raised_arm_grazes
section 5 test_the_plate_can_be_raised_that_high_on_the_riding_keys \
	test_the_plate_does_not_follow_the_eyes test_the_glass_freezes_the_plate_where_it_stood \
	test_a_bot_second_puts_the_plate_between_the_rifle_and_its_primary
section 6 test_the_eased_wheel_takes_the_same_ticks_and_crosses_at_the_half
section 7 test_a_version_3_file_moves_mouse_aim_onto_cs_scale \
	test_the_crosshair_survives_a_save_and_resets_on_its_own test_cm_per_360_is_cs_arithmetic

if [[ "$QUICK" != "1" ]]; then
	echo "== §2 the drawn aim, over 80 ms / 5%"
	if OUT="$OUT/shot" DRAWN=1 tools/shot_check.sh >"$OUT/shot.log" 2>&1; then
		grep -E "found a rider|unexplained" "$OUT/shot.log" | sed 's/^/   /'
	else
		verdict[2]=FAIL
		tail -8 "$OUT/shot.log" | sed 's/^/   /'
	fi
	sleep 2
	echo "== §6 a round through the eased wheel, host and client agreeing"
	if OUT="$OUT/round" tools/round_check.sh >"$OUT/round.log" 2>&1; then
		grep -E "ROUND CHECK" "$OUT/round.log" | sed 's/^/   /'
	else
		verdict[6]=FAIL
		tail -8 "$OUT/round.log" | sed 's/^/   /'
	fi
fi

echo
for n in 1 2 3 4 5 6 7; do
	echo "   §$n ${verdict[$n]}"
	[[ "${verdict[$n]}" == PASS ]] || fails=$((fails + 1))
done
echo
if [[ $fails -eq 0 ]]; then
	echo "fp check: PASS"
else
	echo "fp check: FAIL ($fails section(s))"
	exit 1
fi
