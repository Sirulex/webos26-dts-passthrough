# LG G5 webOS 26 controls and diagnostics

## webOS TV app

See the [main README](../../README.md#build-the-tv-app) for app packaging and installation on firmware `43.21.96`. The app uses the same enable and disable scripts as the standalone controls. [Boot and rollback](../../docs/boot-persistence.md)

## Standalone controls

On the rooted test TV, place the [pinned upstream module and loader](../../inputs/README.md) and the built `tools/webos26/gate/dts_gate.ko` in `/tmp/earc`. Copy the contents of `tools/webos26/controller/` to the same directory. Run the following during an authorized test window.

```sh
sh /tmp/earc/enable-dts.sh
sh /tmp/earc/disable-dts.sh
```

Enable verifies the expected kernel release and module hash, runs the upstream loader in DTS-HD mode, and checks the live gate and self-test flags. Switch HDMI away and back if audio was already playing. Disable stops capture, unloads the module, and uses the gate probe to check the stock instructions. These commands apply to the current session. Use the app to manage automatic startup.

## Diagnostics

- `enable-dts.sh --capture` starts a timeline, format-change snapshots and a kernel log under `/tmp/earc`. `capture-props.sh` follows the changing ADEC slot and HDMI DSP instance. `disable-dts.sh` stops the capture.
- `gate/` builds the stock-gate verification probe included in the IPK.
- `probe/` builds a read-only decoder status and break-hook probe.
- `introspect/` builds the [read-only codec/type-table dump](introspect/README.md) and contains the offline disassembly tool and its tests.

Use `bash scripts/build.sh` to build the probes. See the [investigation](../../docs/investigation.md) and [validation record](../../docs/validation.md) for the target-specific findings.
