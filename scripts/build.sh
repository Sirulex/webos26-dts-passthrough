#!/bin/sh
# Build the webOS 26 (43.21.96 / 6.12.44-352) modules against the local
# prepared upstream tree. No TV contact, no installation.
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
src="$root/build/linux-6.12.44"
[ -f "$src/include/config/kernel.release" ] || {
	echo "missing prepared kernel tree: $src (see docs/porting.md)" >&2
	exit 1
}
[ "$(cat "$src/include/config/kernel.release")" = '6.12.44-352' ] || {
	echo 'expected the prepared 6.12.44-352 kernel tree (see docs/porting.md)' >&2
	exit 1
}

for module in gate probe introspect; do
	dir="$root/tools/webos26/$module"
	make -C "$src" M="$dir" ARCH=arm64 LLVM=1 KBUILD_MODPOST_WARN=1 modules
	ko="$dir/dts_$module.ko"
	llvm-strip --strip-debug "$ko" 2>/dev/null || true
	modinfo "$ko" | sed -n '1,8p'
done
