# Runtime codec/type-table introspection (webOS 26, 43.21.96)

Read-only helper that dumps the parts of the 6.12.44 audio driver that translate
an incoming bitstream into a DSP codec/mode and an eARC type, so the numbers can
be read from the running kernel instead of guessed. A real bitstream is used as
a reference: with Dolby MAT playing, the tables must reproduce
`codec=4 mode=4` and `Codec_type=7`, which is what the driver actually
configured.

The module reads through `copy_from_kernel_nofault()` without patching code
or registering probes. Collection temporarily loads it and saves the kernel
log on the TV.

## Why runtime and not the image

The raw vendor `Image` is kept outside Git. The target has no `/proc/kcore`.
The module uses addresses from the live `/proc/kallsyms` and verifies the
release and all four `target.h` fingerprints, including the stock gate, before
dumping `.text` and `.rodata`.

## Usage

Deactivate DTS first so the gate is stock. Copy `dts_introspect.ko` and
`collect.sh` to the TV for the authorized capture.

```sh
# offline: build the module
bash scripts/build.sh

# on the TV, with a stream playing
mkdir -p /tmp/dts && cp dts_introspect.ko collect.sh /tmp/dts/
cd /tmp/dts && sh collect.sh mat
#   -> /tmp/dts_introspect.mat.0.txt   (disassembly of the fixed symbol list)
# optionally one or more extra read-only ranges (addresses,lengths):
cd /tmp/dts && sh collect.sh names 0xffffffc081f5d6d0,0xffffffc081f65320 0x60,0x50

# offline: rebuild ELF sections at their real VMAs and disassemble
python3 tools/webos26/introspect/dump.py -o build/webos26-introspect dump.txt
#   -> build/webos26-introspect/runs.txt, disasm.txt, elf/
```

`dump.py` needs `llvm-objdump` (`--objdump PATH` to override). `adrp`/`add`
pairs then resolve to the absolute address of the `.rodata` they read, so table
follow-ups are direct.

`collect.sh` streams with `dmesg -W`: the ring buffer is at its cap on this
firmware and the HDMI driver logs continuously, so reading `dmesg` after the
fact loses most of the dump.

## Dumped symbols

| Symbol | Address | Size |
| --- | --- | --- |
| `output_set_type` | `0xffffffc08101751c` | `0x23c` |
| `_get_output_format_set_type` | `0xffffffc081037e28` | `0x1a0` |
| `_get_output_format` | `0xffffffc081038320` | `0x580` |
| `convert_type` | `0xffffffc081036bb0` | `0x148` |
| `sndout_codec_convert_output_codec` | `0xffffffc081036cf8` | `0xd4` |
| `sndout_arc_convert_output_codec` | `0xffffffc08103734c` | `0x56c` |
| `input_codec_convert_output_codec` | `0xffffffc081036af4` | `0xbc` |
| `_decoded_info_convert_input_codec` | `0xffffffc081034ea0` | `0x94` |
| `alsa_decoder_codec` | `0xffffffc08103219c` | `0x4f4` |
| `adecoder_codec` | `0xffffffc08101dab4` | `0x1f4` |
| `decoder_get_codec` / `decoder_set_codec` | `0xffffffc081008108` / `0xffffffc081008318` | `0x8` / `0x2f4` |
| `audio_hal_earc_set_output_format` | `0xffffffc08105b994` | `0x324` |
| `output_set_format` | `0xffffffc081016c58` | `0xb4` |

Sizes are the distance to the next symbol in `/proc/kallsyms`.

## MAT reference run

Live state while dumping (`adec.p1`, `HDMI_PORT0` = TV HDMI1, eARC to the AVR):

```
adec.p1: Open=1 Start=1 UserCodec=MAT CurCodec=MAT SrcCodec=MAT SrcSamplingRate=48000
dsp0/hdmi1/021c0001: start=1 codec=4 mode=4 channel-num=2 sampling-freq=192000 data-drop-mode=1
sndout [ARC]: OutputCodec=Pass-Through Set_type=2 Codec_type=1 Mix_option=1
sndout [EARC]: Set_type=2 Codec_type=7
```

## Tables found

**Internal codec id -> log name**, used by `adecoder_codec()`: base
`0xffffffc081b9a730`, 21 entries of `0x10` at `0xffffffc081b9a780`, first `u32`
is the id, `+8` is a `char *`.

| id | name | id | name |
| --- | --- | --- | --- |
| 0 | `UNKNOWN` | 11 | `WMA_PRO` |
| 1 | `PCM` | 12 | `VORBIS` |
| 2 | `EAC3` | 13 | `AMR_WB` |
| 3 | `EAC3` | 14 | `AMR_NB` |
| 4 | `AC4` | 15 | `ADPCM` |
| 5 | `MAT` | 16 | `FLAC` |
| 6 | `TRUE_HD` | 17 | `OPUS` |
| 7 | `AAC` | 19 | `AAC_ELD` |
| 8 | `MP3` | 20 | `RA8` |
| 9 | `MPEG_H` | | |
| 10 | `DRA` | | |

The table ends at `0xffffffc081b9a8c0`; ids `18` and everything above `20` are
absent. **There is no DTS entry in this build.**

**Internal codec -> output codec**, `input_codec_convert_output_codec()`
(branch table, no `.rodata`):

| internal | output | | internal | output |
| --- | --- | --- | --- | --- |
| 0 `UNKNOWN` | 3 | | 5 `MAT` | 4 |
| 1 `PCM` | 1 | | 8 `MP3` | 3 |
| 2 `EAC3` | 2 | | 6 `TRUE_HD` | 0 |

`MAT -> 4` reproduces the DSP `codec=4` that the live MAT stream shows, so the
DSP `codec` property carries this *output codec* enum, not the internal id
(internal `MAT` is 5).

**Public codec gate**, `alsa_decoder_codec()` around `0xffffffc08103226c`:

```
bl   aud_hal_dts_supported
tbnz w0, #0, continue
sub  w0, w19, #0x30        ; w19 = public codec id
cmp  w0, #0x5              ; 0x30..0x35
b.ls blocked               ; DTS family enters the "unsupported" path
```

The public DTS ids on this build are `48..53` (`0x30..0x35`), including
`48` for core and `51` for HD. The gate controls whether the driver accepts
these public IDs. A second byte table at `0xffffffc081b9dc40`,
indexed by `public codec - 1` (65 entries, default `2`), maps every DTS id to
`2`; it is not the internal-codec map.

The `.rodata` string block at `0xffffffc081f65320` holds `UNKNOWN_AAC`,
`UNKNOWN_MPEG`, `UNKNOWN_EAC3`, `UNKNOWN_MAT` and `UNKNOWN_DTS_HD`, i.e.
`DTS_HD` exists there only as the name of an unsupported format. That matches
the live capture (`UserCodec=DTS_HD`, `CurCodec=UNKNOWN`) and the internal
codec table above, which has no DTS id at all.

## Relation to the working route

- Stock DSP codec values `1..4` are PCM, EAC3, MP3 and MAT. DTS core and DTS-HD
  worked with DSP codec values `5` and `6` when passed through LG's own property
  write. Earlier attempts to configure the input DSP directly reset the TV.
- The internal codec table and aaudio graph lack a DTS decoder. Opening the
  gate allows DTS classification. The passthrough module supplies LG's DSP
  configuration and selects its compressed bypass.
- `audio_hal_earc_set_output_format()` derives the type bits from the output
  format. LG's `Codec_type` reporting differed between MAT and the working DTS
  route. The active DSP and receiver display confirmed the tested DTS formats.
  See the [investigation](../../../docs/investigation.md).
