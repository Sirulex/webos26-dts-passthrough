# LG G5 webOS 26 audio investigation

The observations here apply to firmware `43.21.96` (`6.12.44-352`), with an HDMI 1 source and a receiver connected over eARC. The [validation record](validation.md) gives the playback and rollback evidence.

## Target and decoder state

The uncompressed LG kernel image has SHA-256 `859189a41f6d3de71bfdd0bf47afaae257a539443e958c26f489d9e63c86dd5d`. `_stext` is at runtime address `0xffffffc080098000` and raw image offset `0x10000`. The fingerprint arrays and addresses are in [target.h](../tools/webos26/target.h).

| Symbol | Runtime address |
| --- | --- |
| `aud_hal_dts_supported` | `0xffffffc081056b38` |
| `aarch64_insn_patch_text` | `0xffffffc0814cf84c` |
| `_set_output` | `0xffffffc08103bff4` |
| `_cb_output_status` | `0xffffffc081016700` |
| `_proc_adec_status_show` | `0xffffffc081033080` |
| `adecoder_open` / `adecoder_start` / `adecoder_codec` | `0xffffffc08101d318` / `0xffffffc08101d6d0` / `0xffffffc08101dab4` |

`/proc/lgtv-driver/audio/adec.p<N>` uses `0xffffffc082a86f20 + N * 0x60`.

| Offset | Field |
| --- | --- |
| `0x08` | Open flag, bit 0 |
| `0x0a` | Started flag |
| `0x0c` | Internal connect index (`HDMI_PORT0` → 5, `HDMI_PORT2` → 7) |
| `0x14` | Public source codec (`1` for PCM, `21` for MAT, `48` for DTS core, `51` for DTS-HD) |
| `0x18` | User codec override, with `0` following the source |

The active ADEC slot and DSP instance can change on HDMI renegotiation. `capture-props.sh` resolves both on each sample.

## What the stock path does

Stock `aud_hal_dts_supported` returns zero, so `alsa_decoder_codec` rejects public codec IDs `48..53`. Opening the gate allowed LG to classify the bitstream as `DTS_HD`, with `CurCodec=UNKNOWN`. The internal decoder table lacks DTS entries and the audio graph has no DTS decoder block. The gate alone left the HDMI DSP on its PCM configuration.

Live Dolby MAT provided the compressed-route reference. Its public ADEC codec is `21`, its internal codec is `5`, and its DSP uses `codec=4 mode=4` at 192 kHz. LG reports `[EARC] Codec_type=7` for that input and selects the `out100` route. The [runtime introspection notes](../tools/webos26/introspect/README.md) record the tables and addresses. Keep the public, internal, DSP, output-event, and eARC codec values separate.

Two earlier experiments reset the TV. The first changed the live DSP properties after creating the compressed graph. The second wrote the properties and manually started the input DSP. An audio-service restart with the gate open still left the DTS input processor stopped. The working path lets LG configure and start the DSP in its own order.

## Working passthrough path

The pinned `earc_route` module from `dts_restore_plus` derives the relevant sites from the running kernel. Its loader compares kernel-module ABI details against the TV's own stock modules. The module checks the code and runs a kprobe redirect self-test before opening the DTS gate. The stock kprobe break handlers are already registered on this kernel. The audit reports `__vfs_write` missing as expected on 6.12 and resolves `vfs_write` for the live path.

- `_set_output` uses LG's compressed bypass for a matching started DTS decoder and eARC output mask `0x20`.
- The module rewrites LG's own HDMI input property call to set DTS core DSP `codec=5 mode=1` or DTS-HD `codec=6 mode=4` for the tested transports.
- The HD output-status hook admits DTS event codec `7` through a callback bounded at `4`. A separate name lookup fix protects the six-entry table when that event is logged.

The observed graph was `input_1_out100 → decoder_1_in100 → renderer_1_in100` and `renderer_1_out100 → mixer_0_in100 → output_3_in0`. The receiver confirmed DTS core and DTS-HD even while `[EARC] Codec_type` still reported `1`. The receiver format and active DSP route are the playback evidence.

The app invokes the existing enable and disable scripts. On stock activation and after unload, the repository's `dts_gate` probe checks the exact stock fingerprints with `enable=0`.
