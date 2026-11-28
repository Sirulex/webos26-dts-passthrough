# DTS passthrough for LG G5 on webOS 26

Restore compressed DTS and DTS-HD from **HDMI to eARC** on a rooted LG G5 running firmware **43.21.96** (`6.12.44-352`). The DTS Passthrough TV app shows the current state, activates or deactivates passthrough, and manages optional startup at boot.

![DTS Passthrough app showing the current state, automatic startup, and activation controls](docs/app-screenshot.jpg)

*App preview with simulated TV status.*
DTS core at 48 kHz and DTS-HD at 192 kHz were verified on an LG OLED77G5RLA using HDMI 1 and a Samsung HW-Q950A over eARC. DTS:X object playback, other inputs, and cold boot through the app remain unverified. [Validation details](docs/validation.md)

## Build the TV app

Use a [prepared Linux 6.12.44 tree](docs/porting.md#prepare-the-build-tree), Python 3, the webOS TV CLI (`ares-package`), and the [pinned `earc_route` module and loader](inputs/README.md) under `inputs/webos26/`. The offline tests use `flock` from util-linux.

```sh
bash scripts/build.sh
python3 scripts/package.py
bash scripts/test.sh
(cd build && sha256sum -c io.github.sirulex.lgdtspassthrough_0.1.0_all.ipk.sha256)
```

The IPK is written to `build/io.github.sirulex.lgdtspassthrough_0.1.0_all.ipk`. Build, packaging, and tests run offline once the inputs are in place.

## Install and use

The app requires root access and [Homebrew Channel 0.8.0 or later](https://github.com/webosbrew/webos-homebrew-channel/releases/tag/v0.8.0). Enable eARC and digital audio **Pass Through** on the TV. Set the source to send DTS as a bitstream.

Sideload the IPK with webOS Dev Manager or run the following with your configured `ares-setup-device` name in place of `TV`.

```sh
ares-install --device TV build/io.github.sirulex.lgdtspassthrough_0.1.0_all.ipk
```

- **Activate** loads the session module. If DTS was already playing, switch away from the HDMI input and back to renegotiate.
- **Deactivate** unloads the module and verifies that the stock DTS gate is restored. A stream can keep playing until the next HDMI renegotiation.
- **Install boot hook** enables activation at cold boot. **Remove boot hook** disables automatic startup. The boot setting and the current session are independent.

The controller is specific to this firmware and checks the kernel release, symbol addresses, payload hashes, and stock gate fingerprints. Disable any other DTS patch before activating.

## Technical documentation

- [Manual controls and diagnostics](tools/webos26/README.md)
- [Kernel and DSP investigation](docs/investigation.md)
- [Build preparation and target checks](docs/porting.md)
- [Boot behavior and rollback](docs/boot-persistence.md)

Project code is distributed under GPL-2.0-only. See [LICENSE](LICENSE).
