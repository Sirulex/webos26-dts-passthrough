#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Called by Homebrew Channel's run-parts. Let the audio driver finish starting
# without holding up the other hooks.
app=/media/developer/apps/usr/palm/applications/io.github.sirulex.lgdtspassthrough
[ -r "$app/appinfo.json" ] || exit 0
control=/var/lib/lg-dts-webos26/payload/control.sh
/bin/sh "$control" boot </dev/null >/dev/null 2>&1 &
