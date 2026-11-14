#!/bin/bash
# The Deck's own sensors while an arm is measured (tools/deck_check.sh, v0.18.1).
#
#   telemetry.sh LOG CSV
#
# Started by arm.sh once the profiler prints "[perf] sampling", it writes a row every quarter
# second until the profiler prints "PERF done" or the game exits. Everything is read from sysfs,
# so it needs no root and installs nothing. A sensor that is missing - hwmon names have changed
# between SteamOS releases (jupiter, then steamdeck_hwmon) - is an empty column, not a failure.
#
# Columns: milliseconds since the first row; APU power in watts (amdgpu's slow PPT, the package
# the CPU and GPU share); GPU busy %; GPU clock (MHz); mean CPU clock (MHz); CPU busy % over all
# cores; GPU edge and CPU Tctl temperatures (°C); fan (rpm).
log="$1"
csv="$2"

hw() { # the hwmon directory whose name is one of the arguments
	local h
	for h in /sys/class/hwmon/hwmon*; do
		for want in "$@"; do
			[[ "$(cat "$h/name" 2>/dev/null)" == "$want" ]] && { echo "$h"; return; }
		done
	done
}
gpu="$(hw amdgpu)"
cpu="$(hw k10temp)"
deck="$(hw steamdeck_hwmon jupiter)"
busy="$(ls /sys/class/drm/card*/device/gpu_busy_percent 2>/dev/null | head -n 1)"

rd() { [[ -n "$1" && -r "$1" ]] && cat "$1" 2>/dev/null; }
scaled() { # file, divisor
	local v
	v="$(rd "$1")"
	[[ -n "$v" ]] && awk -v v="$v" -v d="$2" 'BEGIN { printf "%.2f", v / d }'
}
cpu_mhz() {
	cat /sys/devices/system/cpu/cpufreq/policy*/scaling_cur_freq 2>/dev/null \
		| awk '{ s += $1; n++ } END { if (n) printf "%.0f", s / n / 1000 }'
}
cpu_ticks() { awk '/^cpu / { print $2 + $3 + $4 + $5 + $6 + $7 + $8 + $9, $5 + $6 }' /proc/stat; }

echo "t_ms,apu_w,gpu_busy,gpu_mhz,cpu_mhz,cpu_busy,gpu_c,cpu_c,fan_rpm" >"$csv"
read -r total0 idle0 < <(cpu_ticks)
start=$(date +%s%N)
until grep -qE "^(PERF done|EXIT )" "$log" 2>/dev/null; do
	sleep 0.25
	read -r total idle < <(cpu_ticks)
	cpu_busy="$(awk -v t=$((total - total0)) -v i=$((idle - idle0)) \
		'BEGIN { if (t > 0) printf "%.1f", 100 * (t - i) / t }')"
	total0=$total
	idle0=$idle
	printf '%d,%s,%s,%s,%s,%s,%s,%s,%s\n' $((($(date +%s%N) - start) / 1000000)) \
		"$(scaled "$gpu/power1_input" 1000000)" "$(rd "$busy")" \
		"$(scaled "$gpu/freq1_input" 1000000)" "$(cpu_mhz)" "$cpu_busy" \
		"$(scaled "$gpu/temp1_input" 1000)" "$(scaled "$cpu/temp1_input" 1000)" \
		"$(rd "$deck/fan1_input")" >>"$csv"
done
