#!/bin/sh
# enable-dts.sh -- activate DTS / DTS-HD passthrough on the LG G5 webOS 26 target.
#
# Runs on the TV as root. It loads the third-party earc_route kernel module in
# its session mode (mode 7) through that project's own loader, then verifies the
# module's own report. The module is GPL-2.0-only code from
# https://github.com/josippapez/dts_restore_plus (webos25/kmod/); it is not
# redistributed here. Its build for this kernel is pinned by SHA-256 in
# earc_route-6.12.sha256 next to this script.
#
# What the module does on this TV (verified): opens LG's DTS check, accepts the
# DTS-HD event in _cb_output_status, overrides _set_output to LG's eARC bypass,
# and rewrites the codec/mode LG writes to the DSP inside LG's own
# aimc_set_property call (HDMI type 4 -> codec 5, type 202/1202 -> codec 6).
#
# Order matters: load first, then renegotiate the HDMI input (switch away and
# back). A decoder that started before the gate opened stays stopped.
#
# usage: enable-dts.sh [--dir DIR] [--capture] [--help]
#   --dir DIR    directory holding earc_route-6.12.ko and earc-route-load.sh
#                (default /tmp/earc)
#   --capture    also start capture-props.sh (timeline + dumps + dmesg)
set -eu

here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
dir=/tmp/earc
capture=0
expected_release=6.12.44-352

usage() {
    sed -n '2,26p' "$0" | sed 's/^# \{0,1\}//'
}
die() { echo "enable-dts: $*" >&2; exit 1; }

while [ $# -gt 0 ]; do
    case "$1" in
    --dir) [ $# -ge 2 ] || die "--dir needs a value"; dir=$2; shift 2 ;;
    --capture) capture=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
    esac
done

[ "$(id -u)" = 0 ] || die "must run as root on the TV"
release=$(uname -r)
[ "$release" = "$expected_release" ] ||
    die "kernel $release is not the analysed $expected_release; refusing"

ko=$dir/earc_route-6.12.ko
loader=$dir/earc-route-load.sh
[ -f "$ko" ] || die "missing $ko (copy it from dts_restore_plus webos25/restore/kmod-out/)"
[ -f "$loader" ] || die "missing $loader (copy it from dts_restore_plus webos25/kmod/)"

if [ -e /sys/module/earc_route ]; then
    echo "enable-dts: already loaded (gate_open=$(cat /sys/module/earc_route/parameters/gate_open))"
else
    ( cd "$dir" && sha256sum -c "$here/earc_route-6.12.sha256" ) ||
        die "module checksum mismatch; refusing to load"
    sh "$loader" --dts-hd || die "earc-route-load.sh refused (see its message above)"
fi

# Verify what the module says about itself; do not trust the loader's exit code
# alone. The module refuses on its own if a derivation or a site does not match.
for name in gate_open selftest_passed; do
    value=$(cat "/sys/module/earc_route/parameters/$name" 2>/dev/null || echo "")
    [ "$value" = 1 ] || die "module reports $name=$value, expected 1"
done
state() {
    printf '%s=%s ' "$1" "$(cat "/sys/module/earc_route/parameters/$1" 2>/dev/null || echo '?')"
}
echo -n "enable-dts: active: "
for p in gate_open gate_opened_by_us selftest_passed hd_probes_registered hooks_registered; do
    state "$p"
done
echo

if [ "$capture" = 1 ]; then
    : > "$dir/capture.out"
    setsid sh -c "exec sh '$here/capture-props.sh' '$dir' >>'$dir/capture.out' 2>&1" \
        </dev/null >/dev/null 2>&1 || true
    sleep 2
    if [ -f "$dir/capture.pid" ]; then
        echo "enable-dts: capture running (pid $(cat "$dir/capture.pid")), logs in $dir"
    else
        echo "enable-dts: warning: capture did not start; see $dir/capture.out" >&2
    fi
fi

echo "enable-dts: now renegotiate the HDMI input (switch the input away and back,"
echo "            or replug the source) so the decoder starts with the gate open."
echo "            Stop with: sh $here/disable-dts.sh${dir:+ --dir $dir}"
