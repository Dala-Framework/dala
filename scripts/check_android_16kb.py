#!/usr/bin/env python3
"""Check Android ELF shared libraries for 16 KB page-size compatibility.

Usage:
  python3 scripts/check_android_16kb.py [PATH ...]
  python3 scripts/check_android_16kb.py --min-align 16384 path/to/jniLibs

PATH may be a .so file, a directory (scanned recursively), or a .tar/.tar.gz/.tar.lz/.zip
archive member listing is not supported; extract first. Exits non-zero if any ELF .so has
a PT_LOAD segment with p_align < min-align.
"""

from __future__ import annotations

import argparse
import glob
import os
import struct
import sys
from typing import Iterable


PT_LOAD = 1


def iter_so_files(paths: Iterable[str]) -> Iterable[str]:
    for path in paths:
        if os.path.isdir(path):
            for root, _, files in os.walk(path):
                for name in sorted(files):
                    if name.endswith(".so"):
                        yield os.path.join(root, name)
        else:
            matches = glob.glob(path)
            if matches:
                for match in sorted(matches):
                    if os.path.isdir(match):
                        yield from iter_so_files([match])
                    else:
                        yield match
            else:
                yield path


def elf_load_alignments(path: str) -> list[int]:
    with open(path, "rb") as f:
        ident = f.read(16)
        if len(ident) < 16 or ident[:4] != b"\x7fELF":
            raise ValueError("not an ELF file")

        ei_class = ident[4]
        ei_data = ident[5]
        if ei_data != 1:
            raise ValueError(f"unsupported ELF endianness: {ei_data}")
        endian = "<"

        if ei_class == 2:
            hdr = f.read(48)
            if len(hdr) < 48:
                raise ValueError("truncated ELF64 header")
            (_e_type, _e_machine, _e_version, _e_entry, e_phoff, _e_shoff, _e_flags, _e_ehsize, e_phentsize, e_phnum,
             _e_shentsize, _e_shnum, _e_shstrndx) = struct.unpack(endian + "HHIQQQIHHHHHH", hdr)
        elif ei_class == 1:
            hdr = f.read(36)
            if len(hdr) < 36:
                raise ValueError("truncated ELF32 header")
            (_e_type, _e_machine, _e_version, _e_entry, e_phoff, _e_shoff, _e_flags, _e_ehsize, e_phentsize, e_phnum,
             _e_shentsize, _e_shnum, _e_shstrndx) = struct.unpack(endian + "HHIIIIIHHHHHH", hdr)
        else:
            raise ValueError(f"unsupported ELF class: {ei_class}")

        aligns: list[int] = []
        for i in range(e_phnum):
            f.seek(e_phoff + i * e_phentsize)
            ph = f.read(e_phentsize)
            if ei_class == 2:
                p_type, _p_flags, _p_offset, _p_vaddr, _p_paddr, _p_filesz, _p_memsz, p_align = struct.unpack(endian + "IIQQQQQQ", ph[:56])
            else:
                p_type, _p_offset, _p_vaddr, _p_paddr, _p_filesz, _p_memsz, _p_flags, p_align = struct.unpack(endian + "IIIIIIII", ph[:32])
            if p_type == PT_LOAD:
                aligns.append(int(p_align))
        return aligns


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("paths", nargs="+", help=".so file(s) or directories to scan")
    parser.add_argument("--min-align", type=int, default=16384, help="minimum required PT_LOAD alignment (default: 16384)")
    args = parser.parse_args(argv)

    bad = 0
    checked = 0
    for path in iter_so_files(args.paths):
        if not os.path.exists(path):
            print(f"MISS {path}")
            bad += 1
            continue
        if not path.endswith(".so"):
            continue
        try:
            aligns = elf_load_alignments(path)
        except Exception as e:
            print(f"SKIP {path}: {e}")
            continue
        checked += 1
        ok = bool(aligns) and all(a >= args.min_align for a in aligns)
        status = "OK" if ok else "BAD"
        align_str = " ".join(hex(a) for a in aligns) if aligns else "(no PT_LOAD)"
        print(f"{status} {path} pt_load_align={align_str}")
        if not ok:
            bad += 1

    print(f"checked={checked} bad={bad} min_align={args.min_align}")
    return 1 if bad else 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
