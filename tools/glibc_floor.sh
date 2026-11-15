#!/usr/bin/env bash
# The newest glibc each library asks for, one line each: "2.28  path".
# With MAX=x.y set, a library that asks for more is marked and the exit status is 1 (v0.18.4).
#
#   tools/glibc_floor.sh native/bin/libqsj_native.linux.*.so
#   MAX=2.28 tools/glibc_floor.sh export/linux/libqsj_native.*.so
#
# The floor that matters is Godot's own: its Linux binary asks for 2.28. A library built with this
# machine's g++ asked for 2.38 at v0.18.1, from the C++ runtime linked into it, and failed to load
# on Ubuntu 22.04, Debian 12 and SteamOS 3.4.
set -uo pipefail

status=0
for lib in "$@"; do
	if [[ ! -f "$lib" ]]; then
		echo "missing  $lib"
		status=1
		continue
	fi
	need="$(objdump -T "$lib" 2>/dev/null | grep -oE 'GLIBC_[0-9]+\.[0-9]+(\.[0-9]+)?' |
		sed 's/^GLIBC_//' | sort -uV | tail -1)"
	mark=""
	if [[ -n "${MAX:-}" && -n "$need" && "$(printf '%s\n%s\n' "$need" "$MAX" | sort -V | tail -1)" != "$MAX" ]]; then
		mark="  (over $MAX)"
		status=1
	fi
	echo "${need:-none}  $lib$mark"
done
exit "$status"
