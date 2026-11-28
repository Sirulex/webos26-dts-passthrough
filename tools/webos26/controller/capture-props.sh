#!/bin/sh
# capture-props.sh -- timeline + dmesg capture for the webOS 26 DTS tests.
#
# Runs on the TV until stopped. Writes into $1 (default /tmp/earc):
#   timeline.log  one line every 2 s: input instance, HDMI codec/rate, ADEC
#                 slot, DSP prop, ARC/EARC type fields, module counters
#   dumps.log     full state block whenever the DTS format changes
#   dmesg.log     streamed kernel log (rotated at 20 MB)
#   capture.pid   pid of this script, so disable-dts.sh can stop it
#   capture.out   stderr of the capture loop
#
# The DSP instance directory and the ADEC slot change when the input is
# re-attached (`dsp0/hdmi1/021c0001` -> `021c0002`), so both are resolved every
# iteration instead of being fixed at start:
#   - ADEC slot: a started DTS slot wins, then any started slot, then p1.
#   - DSP prop: an instance whose hdmi-port equals the slot's Connect port and
#     that is started; a started DTS codec (5/6) wins, then any started one.
#
# Read-only: it never writes to the DSP, the module or ALSA.
set -u
out=${1:-/tmp/earc}
mkdir -p "$out"
: >> "$out/timeline.log"
: >> "$out/dumps.log"
: > "$out/dmesg.log"
echo $$ > "$out/capture.pid"

dm=
cleanup() {
    [ -n "$dm" ] && kill "$dm" 2>/dev/null
    rm -f "$out/capture.pid"
}
trap cleanup EXIT
trap 'cleanup; exit 0' INT TERM HUP

dmesg -W > "$out/dmesg.log" 2>&1 &
dm=$!

prop=
adec=

# field PREFIX FILE -- print the value after PREFIX, which includes the
# separator ("Start=", "codec=(int)").
field() {
    sed -n "s/^$1//p" "$2" 2>/dev/null | head -1
}
line_of() {
    grep -E "$1" "$2" 2>/dev/null | tr '\n' ' '
}

resolve_adec() {
    for f in /proc/lgtv-driver/audio/adec.p0 /proc/lgtv-driver/audio/adec.p1; do
        [ -f "$f" ] || continue
        case "$(field "UserCodec=" "$f")" in
        DTS*) [ "$(field "Start=" "$f")" = 1 ] && { adec=$f; return; } ;;
        esac
    done
    for f in /proc/lgtv-driver/audio/adec.p0 /proc/lgtv-driver/audio/adec.p1; do
        [ -f "$f" ] || continue
        [ "$(field "Start=" "$f")" = 1 ] && { adec=$f; return; }
    done
    adec=/proc/lgtv-driver/audio/adec.p1
}

resolve_prop() {
    port=$1
    # Keep the current instance while it still matches, so the timeline does
    # not flap between two started instances of the same port.
    if [ -n "$prop" ] && [ -f "$prop" ] &&
        [ "$(field 'hdmi-port=(int)' "$prop")" = "$port" ]; then
        return
    fi
    best=
    for p in /proc/aaudio/processors/dsp*/hdmi*/*/prop; do
        [ -f "$p" ] || continue
        [ "$(field 'hdmi-port=(int)' "$p")" = "$port" ] || continue
        st=$(field 'start=(int)' "$p")
        codec=$(field 'codec=(int)' "$p")
        case "$st:$codec" in
        1:5|1:6) best=$p; break ;;
        1:*) [ -z "$best" ] && best=$p ;;
        esac
    done
    prop=$best
}

while :; do
    ts=$(date +%H:%M:%S)

    resolve_adec
    resolve_prop "$(field "Connect=" "$adec" | sed 's/^HDMI_PORT//')"

    hdmi=$(line_of '^(Codec|SamplingRate)=' /proc/lgtv-driver/audio/hdmi)
    astate=$(line_of '^(Open|Start|UserCodec|CurCodec)=' "$adec")
    if [ -n "$prop" ]; then
        dsp=$(line_of '^(codec|mode|start|drop|data-drop-mode|channel-num|sampling-freq)=' "$prop")
        inst=${prop#/proc/aaudio/processors/}
        inst=${inst%/prop}
    else
        dsp="no-instance"
        inst="-"
    fi
    arc=$(sed -n '/^\[ARC\]/,/^\[EARC\]/p' /proc/lgtv-driver/audio/sndout 2>/dev/null |
        grep -E '^(OutputCodec|Set_type|Codec_type|Mix_option)=' | tr '\n' ' ')
    earc=$(sed -n '/^\[EARC\]/,/^\[BLUETOOTH\]/p' /proc/lgtv-driver/audio/sndout 2>/dev/null |
        grep -E '^(Set_type|Codec_type|Mix_option)=' | tr '\n' ' ')
    par=''
    for p in calls_seen calls_matched overrides hd_status_seen hd_status_accepts \
        hd_name_seen hd_name_fixes input_starts input_properties; do
        par="$par$p=$(cat "/sys/module/earc_route/parameters/$p" 2>/dev/null) "
    done
    echo "$ts | ${adec##*/} hdmi[$hdmi] | $inst dsp[$dsp] | arc[$arc] | earc[$earc] | $par" \
        >> "$out/timeline.log"

    case "$hdmi" in
    *Codec=DTS*)
        # One full dump per distinct DTS format state (no external tools: the
        # image has no cksum).
        key=$(printf '%s%s%s' "$inst" "$dsp" "$astate" | tr -d ' ')
        if [ "$key" != "${last:--}" ]; then
            last=$key
            {
                echo "==== full dump $ts inst=$inst adec=${adec##*/} key=$key"
                echo "-- adec.p0"; cat /proc/lgtv-driver/audio/adec.p0
                echo "-- adec.p1"; cat /proc/lgtv-driver/audio/adec.p1
                [ -n "$prop" ] && { echo "-- dsp ${prop#/proc/aaudio/processors/}"; cat "$prop"; }
                echo "-- sndout"; cat /proc/lgtv-driver/audio/sndout
                echo "-- route"; grep -E '\-> ' /proc/aaudio/dot_block_connection
            } >> "$out/dumps.log"
        fi
        ;;
    esac

    if [ "$(wc -c < "$out/dmesg.log" 2>/dev/null || echo 0)" -gt 20000000 ]; then
        mv "$out/dmesg.log" "$out/dmesg.1.log"
        kill "$dm" 2>/dev/null
        dmesg -W > "$out/dmesg.log" 2>&1 &
        dm=$!
    fi
    sleep 2
done
