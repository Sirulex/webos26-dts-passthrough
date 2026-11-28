# Build preparation and exact-target checks

The target is the LG G5 on webOS 26 firmware `43.21.96`, with kernel release `6.12.44-352` and AArch64 kernel modules. Use the [reference inputs](../inputs/README.md) for this build.

## Prepare the build tree

Use a Linux workstation with a host C compiler, Clang, LLD, LLVM binutils, GNU make, flex, bison, `bc`, `tar`, `xz`, and `modinfo` from kmod. The reference build used Clang/LLVM 21.1.8. Place a local Linux 6.12.44 archive and the extracted target configuration in `inputs/webos26/`.

```sh
printf '%s  %s\n' \
  b650210ed3027b224969d148aa377452a9aad3ae7f2851abedd31adfef16bdae \
  inputs/webos26/linux-6.12.44.tar.xz | sha256sum -c -
mkdir -p build
tar -xJf inputs/webos26/linux-6.12.44.tar.xz -C build
cp inputs/webos26/6.12.44.config build/linux-6.12.44/.config
make -C build/linux-6.12.44 ARCH=arm64 LLVM=1 HOSTCC=cc LOCALVERSION=-352 \
  olddefconfig modules_prepare
bash scripts/build.sh
```

This prepares headers and host tools for external modules. A preparation-only tree can emit missing `Module.symvers` warnings. The repository's gate probe uses the TV's firmware-specific instruction fingerprints. The upstream `earc_route` loader checks ABI layout, vermagic, and required symbols against the running TV before loading. The gate probe's reference vermagic is `6.12.44-352 SMP preempt mod_unload aarch64`.

## Analyze another firmware

Record the exact model, firmware, `uname -r`, and active kernel slot. For existing private captures, use the uncompressed ARM64 `Image`, the live core symbol addresses, a stock module from the same build, and the embedded kernel configuration. The reference firmware had `/proc/config.gz` disabled. Linux's `scripts/extract-ikconfig` can recover the configuration from the unpacked image. Make any device reads during an authorized window and keep the captures private.

Use the image to verify each code fingerprint, the runtime base and symbol addresses, the decoder state layout, and the separate codec and event mappings. Compare vermagic, module relocations and ABI against a stock module. Verify the DSP input instance, bypass graph, and eARC output independently. A release string may be reused by a different kernel build. The current addresses and fingerprints are tied to [the analyzed image](investigation.md#target-and-decoder-state).

For a hardware test, start with the loader's ABI check and a temporary controlled session. Confirm DTS core, DTS-HD, receiver format, and stock-gate restoration, then exercise Dolby/PCM, input transitions, and boot separately. Keep automatic startup disabled until the temporary session and rollback have passed. See the [validation record](validation.md) for the checks completed on the reference TV.
