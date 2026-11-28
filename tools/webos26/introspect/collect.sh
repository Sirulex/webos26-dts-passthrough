#!/bin/sh
# Read-only runtime introspection window for the webOS 26 codec/type tables.
#
# Run on the TV with a real bitstream playing. Loads dts_introspect, lets it
# dump the driver's codec/type mapping code, unloads it again and, if asked,
# repeats with one extra table range. Nothing is written: no DSP prop, no ALSA
# control, no module patch. The only side effect is the temporary insmod.
#
# dmesg is at its ring-buffer cap on this firmware and the HDMI driver logs
# continuously, so the dump is streamed with `dmesg -W` (new entries only)
# instead of read back afterwards.
#
# usage: collect.sh <dump-name> [addrs lens]
#   addrs/lens are comma-separated lists of extra read-only table ranges,
#   e.g. collect.sh strings 0xffffffc081f5d6d0,0xffffffc081f65320 64,80
set -u
name=${1:-mat}
here=$(dirname "$0")
mod=$here/dts_introspect.ko

[ -f "$mod" ] || { echo "missing $mod" >&2; exit 1; }

follow=
stop_follow() {
    [ -n "$follow" ] && { kill "$follow" 2>/dev/null; wait "$follow" 2>/dev/null; follow=; }
}
trap 'stop_follow; rmmod dts_introspect 2>/dev/null' EXIT INT TERM HUP

run() {
    out=$1
    shift
    : > "$out"
    dmesg -W > "$out" 2>/dev/null &
    follow=$!
    sleep 0.5
    if ! insmod "$mod" "$@"; then
        echo "insmod failed: $*" >&2
        stop_follow
        return 1
    fi
    sleep 1
    stop_follow
    rmmod dts_introspect
    grep -c 'dts_introspect:' "$out" | sed "s|^|$out: |"
}

rmmod dts_introspect 2>/dev/null
run "/tmp/dts_introspect.$name.0.txt" || exit 1
if [ $# -ge 3 ]; then
    run "/tmp/dts_introspect.$name.1.txt" \
        "skip_syms=1 dump_addrs=$2 dump_lens=$3" || exit 1
fi

ls -l /tmp/dts_introspect."$name".*.txt
