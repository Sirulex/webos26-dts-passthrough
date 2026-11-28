#!/usr/bin/env python3
"""Offline test for the webOS 26 introspection dump tooling.

Needs no TV and no kernel image: it feeds synthetic dmesg lines through
dump.py's parser and ELF writer, then (if llvm-objdump is installed) checks
that a known instruction is disassembled at the address it was dumped from.
"""
import re
import shutil
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
TOOL = HERE.parent / "dump.py"
sys.path.insert(0, str(HERE.parent))
import dump  # noqa: E402

TEXT = [
    # tag for the first range
    "[  838.099973] dts_introspect: ---- output_set_type @ffffffc08101751c len=12",
    # two instructions, spaced format (%ph)
    "[  838.099981] dts_introspect: ffffffc08101751c: 3f 23 03 d5 c0 03 5f d6",
    # third line of the same range, contiguous
    "[  838.099987] dts_introspect: ffffffc081017524: 00 00 80 52",
    # second, non-contiguous range; compact format (%phN) of an older run
    "[  838.099993] dts_introspect: ffffffc081b9dc40: 01020202020202020202020202020202",
    "[  838.100001] dts_introspect: dump complete",
]


def parse_dump(tmp: Path) -> None:
    src = tmp / "dump.txt"
    src.write_text("\n".join(TEXT) + "\n")
    tags, runs = dump.parse([src])
    assert tags == [("output_set_type", 0xFFFFFFC08101751C, 12)], tags
    assert len(runs) == 2, [hex(r["addr"]) for r in runs]
    assert bytes(runs[0]["data"]) == bytes.fromhex(
        "3f2303d5c0035fd6" "00008052"), runs[0]["data"].hex()
    assert bytes(runs[1]["data"]) == bytes.fromhex(
        "01020202020202020202020202020202"), runs[1]["data"].hex()


def elf_layout(tmp: Path) -> None:
    elf = tmp / "one.elf"
    code = bytes.fromhex("c0035fd6")
    dump.elf64_object(code, 0xFFFFFFC08101751C, elf)
    raw = elf.read_bytes()
    assert raw[:4] == b"\x7fELF", raw[:4]
    assert struct.unpack_from("<H", raw, 16)[0] == 1, "not ET_REL"
    assert struct.unpack_from("<H", raw, 18)[0] == 183, "not aarch64"
    shoff = struct.unpack_from("<Q", raw, 40)[0]
    text_sh = shoff + 64  # section 0 is the null header
    sh_addr = struct.unpack_from("<Q", raw, text_sh + 16)[0]
    sh_off = struct.unpack_from("<Q", raw, text_sh + 24)[0]
    sh_size = struct.unpack_from("<Q", raw, text_sh + 32)[0]
    assert sh_addr == 0xFFFFFFC08101751C, hex(sh_addr)
    assert raw[sh_off:sh_off + sh_size] == code


def full_run(tmp: Path) -> None:
    objdump = shutil.which("llvm-objdump")
    if not objdump:
        print("SKIP: llvm-objdump not installed, disassembly not checked")
        return
    src = tmp / "dump.txt"
    src.write_text("\n".join(TEXT) + "\n")
    out = tmp / "out"
    res = subprocess.run([sys.executable, str(TOOL), "-o", str(out),
                          "--objdump", objdump, str(src)],
                         capture_output=True, text=True, check=False)
    assert res.returncode == 0, res.stderr
    disasm = (out / "disasm.txt").read_text()
    assert re.search(r"ffffffc08101751c:\s+paciasp", disasm), disasm
    assert re.search(r"ffffffc081017520:\s+ret", disasm), disasm
    assert re.search(r"ffffffc081017524:\s+mov\s+w0, #0x0", disasm), disasm


def main() -> int:
    with tempfile.TemporaryDirectory() as tmpdir:
        tmp = Path(tmpdir)
        parse_dump(tmp)
        elf_layout(tmp)
        full_run(tmp)
    print("PASS: webOS 26 introspection dump tooling")
    return 0


if __name__ == "__main__":
    sys.exit(main())
