# Validation on LG G5 webOS 26

## Observed TV behavior

Tested on an LG OLED77G5RLA running firmware `43.21.96` (`6.12.44-352`), with HDMI 1 as the input and a Samsung HW-Q950A over eARC. The TV used digital **Pass Through**.

| Bitstream | Observed DSP state | Receiver display |
| --- | --- | --- |
| DTS core 5.1, 48 kHz | `codec=5 mode=1`, `start=1`, `drop=false` | `DTS Neural:X` |
| DTS-HD, 192 kHz | `codec=6 mode=4`, `start=1`, `drop=false` | `DTS-HD Neural:X` |

Neural:X is the receiver's upmix label. DTS:X object playback remains unverified. The tested module reported `gate_open=1`, `selftest_passed=1`, and `hd_probes_registered=2`. The stock gate fingerprint probe passed after module unload. For a stream already playing, HDMI renegotiation was needed for the route change.

### Dolby with DTS enabled

With a fresh module load, the user played Atmos TrueHD, Atmos E-AC3, E-AC3 7.1 and TrueHD 7.1 and confirmed playback. The hook counters showed activity without DTS matches or overrides.

```text
calls_seen=50   calls_matched=0   overrides=0
hd_status_seen=3   hd_status_accepts=0
hd_name_seen=6   hd_name_fixes=0
input_starts=0   input_properties=0
```

The final input was MAT. Its stock route used DSP `codec=4 mode=4` at 192 kHz and `[EARC] Codec_type=7`. The log showed LG already requesting bypass for public ADEC codec `21`. A leftover DTS-HD codec value (`51`) in an idle slot was ignored because the decoder had stopped.

## Offline checks

`bash scripts/test.sh` runs mocked controller tests for activation, rollback, boot opt-in and removal, startup timeout, target mismatches, integrity failures, and locking. The introspection suite exercises ELF generation and disassembly when `llvm-objdump` is available. The build and package can also be checked independently against the module vermagic and IPK/payload checksums.

App sideloading, live Luna permissions, and cold boot with the installed app hook remain unverified. Other HDMI inputs, internal app audio, other models, and other firmware builds are outside the tested setup. [Boot and rollback](boot-persistence.md)
