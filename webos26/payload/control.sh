#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
set -eu
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export PATH
unset LD_PRELOAD LD_LIBRARY_PATH EARC_LOADER_ROOT
umask 077

here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
release=$(uname -r)
target=6.12.44-352
modules=/sys/module
route=$modules/earc_route
startup=/var/lib/webosbrew/startup.sh
hook=/var/lib/webosbrew/init.d/90-lg-dts-webos26
persistent=/var/lib/lg-dts-webos26
boot_payload=$persistent/payload
hook_source=$boot_payload/boot-hook.sh
run=/run/lg-dts-webos26

die() { printf 'DTS Passthrough: %s\n' "$*" >&2; exit 1; }

boot_state() {
    if [ -L "$hook" ] && [ "$(readlink "$hook")" = "$hook_source" ]; then
        if [ -x "$hook_source" ]; then
            echo installed
        else
            echo broken
        fi
    elif [ -e "$hook" ] || [ -L "$hook" ]; then
        echo conflict
    else
        echo absent
    fi
}

route_active() {
    [ "$(cat "$route/parameters/gate_open" 2>/dev/null)" = 1 ] &&
    [ "$(cat "$route/parameters/selftest_passed" 2>/dev/null)" = 1 ] &&
    [ "$(cat "$route/parameters/probe_registered" 2>/dev/null)" = 1 ] &&
    [ "$(cat "$route/parameters/hd_probes_registered" 2>/dev/null)" = 2 ]
}

runtime_state() {
    if [ "$release" != "$target" ]; then
        echo unsupported
    elif [ ! -d "$route" ]; then
        echo inactive
    elif route_active; then
        echo active
    else
        echo incomplete
    fi
}

require_target() {
    [ "$release" = "$target" ] || die "kernel $release is not the analysed $target"
    # Check locations before loading the absolute-address fingerprint probe.
    # These core symbol addresses match tools/webos26/target.h.
    awk '
        BEGIN {
            addresses["aud_hal_dts_supported"] = "ffffffc081056b38"
            addresses["aarch64_insn_patch_text"] = "ffffffc0814cf84c"
            addresses["_set_output"] = "ffffffc08103bff4"
            addresses["_cb_output_status"] = "ffffffc081016700"
        }
        NF == 3 && $3 in addresses {
            seen[$3]++
            if ($1 == addresses[$3] && $2 ~ /^[Tt]$/) match_count++
        }
        END {
            for (name in addresses) if (seen[name] != 1) exit 1
            exit (match_count != 4)
        }
    ' /proc/kallsyms || die 'target symbols differ from the analysed firmware'
}

require_payload() {
    ( cd "$1" && sha256sum -c SHA256SUMS >/dev/null ) ||
        die 'payload verification failed; reinstall the IPK'
}

require_no_conflict() {
    # A TV can still have modules or startup state from an earlier DTS install.
    for name in dts_gate dts_core_route dts_route gh_dts_native dts_probe dts_introspect dts_observe; do
        [ ! -e "$modules/$name" ] || die "another DTS module is loaded ($name)"
    done
    [ ! -f /var/lib/lg-dts-core/enabled ] || die 'the webOS 25 profile is enabled'
}

activate() {
    require_no_conflict
    if [ -d "$route" ]; then
        route_active || die 'the loaded module is incomplete; deactivate it first'
        return
    fi
    insmod "$here/dts_gate.ko" enable=0 || die 'the stock target fingerprint check failed'
    rmmod dts_gate || die 'could not unload the fingerprint probe'
    if sh "$here/enable-dts.sh" --dir "$here" && route_active; then
        return
    fi
    if [ -d "$route" ]; then
        sh "$here/disable-dts.sh" --dir "$here" || die 'activation failed and cleanup did not finish'
    fi
    die 'activation failed'
}

[ "$(id -u)" = 0 ] || die 'rooted Homebrew Channel access is required'
case "${1:-}" in
    status)
        busy=0
        if [ -f "$run/lock" ] && ! (flock -n 9) 9<"$run/lock"; then
            busy=1
        fi
        startup_available=0
        [ ! -f "$startup" ] || startup_available=1
        boot_failed=0
        [ ! -f "$run/boot-failed" ] || boot_failed=1
        printf 'runtime=%s\nboot=%s\nstartup=%s\nkernel=%s\nbusy=%s\nbootFailed=%s\n' \
            "$(runtime_state)" "$(boot_state)" "$startup_available" "$release" "$busy" "$boot_failed"
        exit 0
        ;;
    activate|deactivate|install-boot|remove-boot|boot) ;;
    *) die 'unknown action' ;;
esac

mkdir -p "$run"
exec 9>"$run/lock"
flock -n 9 || die 'another DTS operation is in progress'

case "$1" in
    remove-boot)
        # Removal also works after an unsupported firmware update.
        case "$(boot_state)" in
            installed|broken)
                rm "$hook"
                rm -rf "$boot_payload"
                rm -f "$run/boot-failed"
                ;;
            conflict) die 'the boot hook path is occupied by another file' ;;
        esac
        exit 0
        ;;
    boot)
        [ "$(boot_state)" = installed ] || exit 0
        exec >"$run/boot.log" 2>&1
        trap 'if [ "$?" -ne 0 ]; then : >"$run/boot-failed"; fi' EXIT
        [ "$release" = "$target" ] || die "unsupported kernel $release"
        seconds=0
        while [ ! -r /proc/lgtv-driver/audio/sndout ] || [ ! -d /proc/aaudio/processors ]; do
            [ "$seconds" -lt 45 ] || die 'audio driver did not become ready'
            sleep 1
            seconds=$((seconds + 1))
        done
        ;;
esac

require_target
require_payload "$here"
case "$1" in
    activate|boot) activate ;;
    deactivate)
        require_no_conflict
        sh "$here/disable-dts.sh" --dir "$here"
        ;;
    install-boot)
        [ -f "$startup" ] || die 'Homebrew Channel startup is not installed'
        case "$(boot_state)" in
            installed) exit 0 ;;
            broken) die 'remove the broken boot hook before reinstalling it' ;;
            conflict) die 'the boot hook path is occupied by another file' ;;
        esac
        require_no_conflict
        sh "$here/earc-route-load.sh" --check
        # Keep the executable boot payload in a private root-owned directory.
        mkdir -p "$persistent"
        stage=$(mktemp -d "$persistent/stage.XXXXXX")
        trap 'rm -rf "$stage"' EXIT
        for name in SHA256SUMS boot-hook.sh control.sh enable-dts.sh disable-dts.sh \
            earc-route-load.sh earc_route-6.12.ko earc_route-6.12.sha256 dts_gate.ko; do
            cp "$here/$name" "$stage/$name"
        done
        chmod 700 "$stage/boot-hook.sh"
        require_payload "$stage"
        rm -rf "$boot_payload"
        mv "$stage" "$boot_payload"
        mkdir -p "$(dirname "$hook")"
        ln -s "$hook_source" "$hook"
        ;;
esac
