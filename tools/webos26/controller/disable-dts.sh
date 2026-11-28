#!/bin/sh
# disable-dts.sh -- deactivate DTS support and prove the kernel is stock again.
#
# Runs on the TV as root. Stops the capture helper, unloads earc_route (which
# restores LG's DTS check on its own), then loads this repository's dts_gate
# probe with enable=0: that probe only passes its fingerprint check while the
# gate instruction is the stock 'mov w0,#0; ret', so a successful load is an
# independent proof that nothing is left patched.
#
# usage: disable-dts.sh [--dir DIR] [--help]
set -eu

here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
dir=/tmp/earc

usage() { sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; }
die() { echo "disable-dts: $*" >&2; exit 1; }

while [ $# -gt 0 ]; do
    case "$1" in
    --dir) [ $# -ge 2 ] || die "--dir needs a value"; dir=$2; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
    esac
done

[ "$(id -u)" = 0 ] || die "must run as root on the TV"

# Stop the capture helper: the pid file first, then any instance started by an
# older copy that had no pid file. The bracket keeps this script from matching
# itself. Escalate to KILL if a copy predates the exit-on-signal trap.
stopped=
if [ -f "$dir/capture.pid" ]; then
    pid=$(cat "$dir/capture.pid" 2>/dev/null || echo "")
    [ -n "$pid" ] && kill "$pid" 2>/dev/null && stopped="$pid"
fi
for pid in $(pgrep -f "capture[-]props" 2>/dev/null || true); do
    kill "$pid" 2>/dev/null && stopped="$stopped $pid"
done
sleep 1
for pid in $(pgrep -f "capture[-]props" 2>/dev/null || true); do
    kill -9 "$pid" 2>/dev/null && stopped="$stopped $pid(kill)"
done
[ -z "$stopped" ] || echo "disable-dts: stopped capture:$stopped"

if [ -e /sys/module/earc_route ]; then
    rmmod earc_route || die "unload refused (is an app holding /dev/earc_route?)"
    echo "disable-dts: earc_route unloaded; module restored the DTS check"
else
    echo "disable-dts: earc_route was not loaded"
fi

probe=
for candidate in "$here/dts_gate.ko" "$here/../gate/dts_gate.ko" "$dir/dts_gate.ko"; do
    [ -f "$candidate" ] && probe=$candidate && break
done
if [ -n "$probe" ]; then
    insmod "$probe" enable=0 || die "gate fingerprint check FAILED - gate is not stock"
    rmmod dts_gate || die "could not unload the verification probe"
    echo "disable-dts: gate verified stock (dts_gate fingerprint check passed)"
else
    echo "disable-dts: warning: dts_gate.ko not found, gate restore only reported by the module" >&2
fi

left=$(lsmod | awk '$1 == "earc_route" || $1 == "dts_gate" ||
    $1 == "dts_core_route" || $1 == "dts_probe" ||
    $1 == "dts_introspect" || $1 == "dts_observe" {print $1}')
[ -z "$left" ] || die "modules still loaded: $left"
[ ! -e /dev/earc_route ] || die "/dev/earc_route still exists"
echo "disable-dts: stock state - no DTS modules, no gate change, no lease device"
