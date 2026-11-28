#!/usr/bin/env python3
"""Turn dts_introspect dmesg dumps into an AArch64 disassembly.

The module prints ``dts_introspect: <addr>: <hex bytes>`` lines for a fixed set
of driver functions plus, optionally, one caller-supplied table range. This
script reassembles those bytes, rebuilds one ELF section per contiguous run at
its real virtual address and disassembles it with llvm-objdump, so ``adrp``/
``add`` pairs resolve to the absolute kernel addresses of the tables they read.

usage: dump.py [-o outdir] [--objdump PATH] dump.txt [dump2.txt ...]
output: <outdir>/runs.txt (summary) and <outdir>/disasm.txt
"""
import argparse
import re
import shutil
import struct
import subprocess
import sys
from pathlib import Path

LINE_RE = re.compile(r"^(?:\[[^\]]*\]\s*)?dts_introspect:\s*([0-9a-f]{16}):\s*((?:[0-9a-f]{2}\s*)+|(?:[0-9a-f]{32,})\s*)$")
TAG_RE = re.compile(r"^(?:\[[^\]]*\]\s*)?dts_introspect:\s*-+\s*(\S+)\s*@([0-9a-f]{16})\s*len=(\d+)")


def elf64_object(code: bytes, vma: int, path: Path) -> None:
    """Minimal ET_REL ELF with one executable section placed at ``vma``."""
    shstr = b"\0.text\0.shstrtab\0"
    code_off = 64
    shstr_off = code_off + len(code)
    shoff = shstr_off + len(shstr)

    def sh(name, typ, flags, addr, offset, size, align=1):
        return struct.pack("<IIQQQQIIQQ", name, typ, flags, addr, offset, size, 0, 0, align, 0)

    shdrs = (sh(0, 0, 0, 0, 0, 0) +
             sh(1, 1, 0x6, vma, code_off, len(code), 4) +
             sh(7, 3, 0, 0, shstr_off, len(shstr)))
    ehdr = struct.pack(
        "<16sHHIQQQIHHHHHH",
        b"\x7fELF\x02\x01\x01" + b"\0" * 9,
        1,            # ET_REL
        183,          # EM_AARCH64
        1,            # version
        0, 0, shoff,
        0,            # flags
        64, 0,        # ehsize, phentsize
        0, 64,        # phnum, shentsize
        3, 2,         # shnum, shstrndx
    )
    path.write_bytes(ehdr + code + shstr + shdrs)


def parse(files):
    tags, runs = [], []
    for path in files:
        cur = {}
        for raw in Path(path).read_text(errors="replace").splitlines():
            m = TAG_RE.match(raw)
            if m:
                tags.append((m.group(1), int(m.group(2), 16), int(m.group(3))))
                cur = {}
                continue
            m = LINE_RE.match(raw)
            if not m:
                continue
            addr = int(m.group(1), 16)
            hexstr = "".join(m.group(2).split())
            if len(hexstr) % 2 or len(hexstr) > 32:
                continue
            data = bytes(int(hexstr[i:i + 2], 16) for i in range(0, len(hexstr), 2))
            if runs and runs[-1]["end"] == addr and runs[-1]["file"] == path:
                runs[-1]["data"] += data
                runs[-1]["end"] = addr + len(data)
            else:
                runs.append({"addr": addr, "end": addr + len(data), "data": bytearray(data),
                             "file": path})
    return tags, runs


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("dumps", nargs="+")
    ap.add_argument("-o", "--outdir", default="build/webos26-introspect")
    ap.add_argument("--objdump", default="")
    args = ap.parse_args()

    objdump = args.objdump or shutil.which("llvm-objdump")
    if not objdump:
        print("llvm-objdump not found; pass --objdump PATH", file=sys.stderr)
        return 1

    tags, runs = parse(args.dumps)
    outdir = Path(args.outdir)
    (outdir / "elf").mkdir(parents=True, exist_ok=True)

    summary = ["# ranges", ""]
    for name, addr, length in tags:
        summary.append(f"{name:36s} @{addr:#014x} len={length}")
    summary += ["", "# contiguous runs", ""]
    disasm = []
    for i, run in enumerate(runs):
        elf = outdir / "elf" / f"run{i:02d}_{run['addr']:#014x}.elf"
        elf64_object(bytes(run["data"]), run["addr"], elf)
        note = ""
        for name, addr, _ in tags:
            if addr == run["addr"]:
                note = f"  ({name})"
                break
        summary.append(f"run{i:02d} @{run['addr']:#014x} {len(run['data']):#07x} bytes"
                       f"{note} [{Path(run['file']).name}]")
        proc = subprocess.run(
            [objdump, "-d", "--triple=aarch64", "--no-show-raw-insn", str(elf)],
            capture_output=True, text=True, check=False)
        if proc.returncode:
            disasm.append(f"## run{i:02d} @{run['addr']:#x}: objdump failed\n{proc.stderr}")
            continue
        disasm.append(f"## run{i:02d} @{run['addr']:#x}{note}\n{proc.stdout.strip()}\n")

    (outdir / "runs.txt").write_text("\n".join(summary) + "\n")
    (outdir / "disasm.txt").write_text("\n".join(disasm))
    print("\n".join(summary))
    print(f"wrote {outdir/'disasm.txt'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
