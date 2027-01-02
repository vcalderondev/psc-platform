#!/usr/bin/env python3
"""Generate and verify redistributable libretro validation fixtures.

Generated files contain no commercial game data.  Two fixtures are obtained
separately because they are third-party content: the Gridlee ROM archive and
the MIT-licensed PSP-Hello-World PBP.  Neither is stored in the repository.
"""

import argparse
import hashlib
import os
import shutil
import struct
import subprocess
import sys
import tempfile
import urllib.request
from pathlib import Path


EXPECTED_SHA256 = {
    "tiny.nes": "a3b7f77fd2dc8bb90551c9225fe63b50870527a00e1265dd7100e01b7eff14a2",
    "tiny.sfc": "e6517e72e94826f196e5fb848454ae1c3bea315b4bd24de27e3182d3e78866cd",
    "tiny.md": "4fb93b66e4df936600e2d97a8036f2fde1f1c377c34252474abc4122cc190303",
    "genesis-tone.md": "a72d805db1dc6821259bd2b3fc5b9008a4a931396f9ac91b4b989e0fc258b1fe",
    "tiny.gb": "33ea650219c05163e9ab640768eaba4801de8fa8b06653fcf9fd28e62dbb4049",
    "greenswap.gba": "2affc479510e625a2eeb087f6c3fb25969e8c3bc32e1490459196f23984607cc",
    "tiny.pce": "5729855af1778947f28dd6965e294eb7f4b9fd62f7ac682e8fba0e5e38c72ade",
    "psx-gpu-fill.exe": "8de7bc0e8e35eea508b38c3ae51998d534dcdc4860afa7fdd93e9a7a36b2e622",
    "smoke2.n64": "35ffb646c6445586267c0cd467eed4e21b1e070a4fa66e2220a9f59b0e50103e",
    "gridlee.zip": "df977ceba0ae1c8d0ecf489ae8423390ff5c7c76ce95f5ee6ba9bc892b18056e",
    "EBOOT.PBP": "6d41f95b4173b2dc0a0efdc567818a0f4d7f5e9162c560cbf1c779b1ad04157a",
}

GRIDLEE_URL = "https://www.mamedev.org/roms/gridlee/gridlee.zip"
PSP_HELLO_PIN = "33f795d0bd9246b649547c6baa2b2aa4e97db278"
PSP_HELLO_URL = (
    "https://raw.githubusercontent.com/NinjaWeedle/PSP-Hello-World/"
    f"{PSP_HELLO_PIN}/EBOOT.PBP"
)


def sha256(path):
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for block in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def valid_file(path):
    return path.is_file() and sha256(path) == EXPECTED_SHA256[path.name]


def checked_copy(source, destination):
    if not source.is_file():
        raise SystemExit(f"fixture source does not exist: {source}")
    expected = EXPECTED_SHA256[destination.name]
    actual = sha256(source)
    if actual != expected:
        raise SystemExit(
            f"fixture source SHA-256 mismatch: {source}: {actual} (expected {expected})"
        )
    shutil.copyfile(source, destination)


def write_nes(path):
    rom = bytearray(b"NES\x1a" + bytes([1, 0, 0, 0])) + bytearray([0xEA] * 16384)
    rom[16:19] = bytes([0x4C, 0x00, 0x80])  # JMP $8000
    for offset in (0x3FFA, 0x3FFC, 0x3FFE):
        rom[16 + offset : 16 + offset + 2] = (0x8000).to_bytes(2, "little")
    path.write_bytes(rom)


def write_snes(path):
    rom = bytearray([0xEA] * 32768)
    rom[0:3] = bytes([0x4C, 0x00, 0x80])  # JMP $8000
    rom[0x7FC0 : 0x7FC0 + 8] = b"LPSX A64"
    rom[0x7FD5] = 0x20  # LoROM, fast ROM header mode
    for offset in (0x7FE4, 0x7FE6, 0x7FE8, 0x7FEA, 0x7FEC, 0x7FEE, 0x7FFA, 0x7FFC, 0x7FFE):
        rom[offset : offset + 2] = (0x8000).to_bytes(2, "little")
    path.write_bytes(rom)


def write_genesis(path, tone=False):
    rom = bytearray([0x4E, 0x71] * 32768)  # NOP sled
    rom[0:4] = (0x00FFFFFC).to_bytes(4, "big")  # Initial stack pointer
    rom[4:8] = (0x00000200).to_bytes(4, "big")  # Reset vector
    rom[0x100:0x200] = bytes(256)
    rom[0x100:0x110] = b"SEGA GENESIS    "
    if tone:
        # Write the PSG tone frequency and volume, then idle.
        code = bytes.fromhex("13fc008400c00011 13fc000c00c00011 13fc009300c00011 60fe")
    else:
        code = bytes([0x60, 0xFE])  # BRA -2
    rom[0x200:0x200 + len(code)] = code
    path.write_bytes(rom)


def write_game_boy(path):
    logo = bytes.fromhex(
        "CEED6666CC0D000B03730083000C000D0008111F8889000EDCCC6EE6DDDDD999BBBB"
        "67636E0EECCCDDDC999FBBB9333E"
    )
    rom = bytearray(32768)
    rom[0x100:0x104] = bytes([0x00, 0xC3, 0x50, 0x01])  # NOP; JP $0150
    rom[0x104:0x134] = logo
    rom[0x134:0x13F] = b"LPSX A64".ljust(11, b"\0")
    rom[0x150:0x152] = bytes([0x18, 0xFE])  # JR -2
    checksum = 0
    for value in rom[0x134:0x14D]:
        checksum = (checksum - value - 1) & 0xFF
    rom[0x14D] = checksum
    path.write_bytes(rom)


def write_pc_engine(path):
    rom = bytearray([0xEA] * 8192)
    rom[0:3] = bytes([0x4C, 0x00, 0xE0])  # JMP $E000
    rom[0x1FFE:0x2000] = (0xE000).to_bytes(2, "little")
    path.write_bytes(rom)


def build_psx_gpu_fill():
    def lui(rt, immediate):
        return (0x0F << 26) | (rt << 16) | (immediate & 0xFFFF)

    def ori(rt, rs, immediate):
        return (0x0D << 26) | (rs << 21) | (rt << 16) | (immediate & 0xFFFF)

    def andi(rt, rs, immediate):
        return (0x0C << 26) | (rs << 21) | (rt << 16) | (immediate & 0xFFFF)

    def addiu(rt, rs, immediate):
        return (0x09 << 26) | (rs << 21) | (rt << 16) | (immediate & 0xFFFF)

    def sw(rt, base, offset):
        return (0x2B << 26) | (base << 21) | (rt << 16) | (offset & 0xFFFF)

    def or_(rd, rs, rt):
        return (rs << 21) | (rt << 16) | (rd << 11) | 0x25

    def branch_ne(rs, rt, offset_words):
        return (0x05 << 26) | (rs << 21) | (rt << 16) | (offset_words & 0xFFFF)

    color_register, value_register, counter = 8, 9, 10
    code = [
        lui(color_register, 0x1F80),  # GP0 port 0x1f801810
        addiu(color_register, color_register, 0x1810),
        ori(counter, 0, 0x80),
    ]
    loop = len(code)
    code += [lui(value_register, 0x0200), or_(value_register, value_register, counter), sw(value_register, color_register, 0)]
    code += [ori(value_register, 0, 0), sw(value_register, color_register, 0)]
    code += [lui(value_register, 0x01E0), ori(value_register, value_register, 0x0280), sw(value_register, color_register, 0)]
    code += [addiu(counter, counter, 1), andi(counter, counter, 0xFF)]
    code += [branch_ne(counter, 0, loop - (len(code) + 1)), 0]
    data = b"".join(struct.pack("<I", word) for word in code)

    header = bytearray(2048)
    header[0:8] = b"PS-X EXE"
    struct.pack_into("<I", header, 0x10, 0x80010000)  # Entry point
    struct.pack_into("<I", header, 0x18, 0x80010000)  # Load address
    struct.pack_into("<I", header, 0x1C, len(data))
    struct.pack_into("<I", header, 0x30, 0x801FFF00)
    return header + data


def workspace_roots():
    configured = os.environ.get("PSC_WORKSPACE")
    if configured:
        yield Path(configured)
    for parent in Path(__file__).resolve().parents:
        if (parent / "repos" / "emulation" / "lpsx-n64").is_dir():
            yield parent
            break


def locate_owned_asset(explicit, environment_name, workspace_relative):
    if explicit:
        return Path(explicit)
    configured = os.environ.get(environment_name)
    if configured:
        return Path(configured)
    for workspace in workspace_roots():
        candidate = workspace / workspace_relative
        if candidate.is_file():
            return candidate
    return None


def generate_owned(output_dir, gba_source, n64_smoke_script):
    output_dir.mkdir(parents=True, exist_ok=True)
    write_nes(output_dir / "tiny.nes")
    write_snes(output_dir / "tiny.sfc")
    write_genesis(output_dir / "tiny.md")
    write_genesis(output_dir / "genesis-tone.md", tone=True)
    write_game_boy(output_dir / "tiny.gb")
    write_pc_engine(output_dir / "tiny.pce")
    (output_dir / "psx-gpu-fill.exe").write_bytes(build_psx_gpu_fill())

    gba_source = locate_owned_asset(
        gba_source,
        "LPSX_GBA_FIXTURE",
        Path("repos/emulation/lpsx-gba/tests/roms/greenswap.gba"),
    )
    if gba_source is None:
        raise SystemExit(
            "greenswap.gba source not found; set PSC_WORKSPACE or pass --gba"
        )
    checked_copy(gba_source, output_dir / "greenswap.gba")

    n64_smoke_script = locate_owned_asset(
        n64_smoke_script,
        "LPSX_N64_SMOKE_SCRIPT",
        Path("repos/emulation/lpsx-n64/tools/smoke-rom.py"),
    )
    if n64_smoke_script is None:
        raise SystemExit(
            "lpsx-n64 smoke generator not found; set PSC_WORKSPACE or pass --n64-smoke"
        )
    with tempfile.TemporaryDirectory(dir=output_dir) as temporary:
        raw_rom = Path(temporary) / "smoke.z64"
        subprocess.run(
            [sys.executable, str(n64_smoke_script), str(raw_rom)],
            check=True,
            stdout=subprocess.DEVNULL,
        )
        image = raw_rom.read_bytes()
    if len(image) > 2 * 1024 * 1024:
        raise SystemExit(f"N64 smoke ROM is unexpectedly large: {len(image)} bytes")
    (output_dir / "smoke2.n64").write_bytes(image.ljust(2 * 1024 * 1024, b"\0"))

    verify(output_dir, external=False)


def download_verified(url, destination):
    temporary = destination.with_name(destination.name + ".part")
    request = urllib.request.Request(url, headers={"User-Agent": "psc-platform-fixtures"})
    try:
        with urllib.request.urlopen(request, timeout=120) as response, temporary.open("wb") as output:
            shutil.copyfileobj(response, output)
        actual = sha256(temporary)
        expected = EXPECTED_SHA256[destination.name]
        if actual != expected:
            raise SystemExit(
                f"download SHA-256 mismatch for {url}: {actual} (expected {expected})"
            )
        temporary.replace(destination)
    finally:
        if temporary.exists():
            temporary.unlink()


def fetch_external(output_dir):
    output_dir.mkdir(parents=True, exist_ok=True)
    psp = output_dir / "EBOOT.PBP"
    if not valid_file(psp):
        supplied = os.environ.get("PSP_EBOOT")
        if supplied:
            checked_copy(Path(supplied), psp)
        else:
            download_verified(PSP_HELLO_URL, psp)

    gridlee = output_dir / "gridlee.zip"
    if not valid_file(gridlee):
        supplied = os.environ.get("GRIDLEE_ZIP")
        if supplied:
            checked_copy(Path(supplied), gridlee)
        else:
            if os.environ.get("GRIDLEE_ACK_NONCOMMERCIAL") != "1":
                raise SystemExit(
                    "Gridlee is distributed by MAMEDEV for non-commercial use. "
                    "Set GRIDLEE_ACK_NONCOMMERCIAL=1 after accepting those terms, "
                    "or pass GRIDLEE_ZIP to a verified local archive."
                )
            download_verified(GRIDLEE_URL, gridlee)
    verify(output_dir, external=True)


def verify(output_dir, external):
    failures = []
    for name, expected in EXPECTED_SHA256.items():
        if not external and name in {"gridlee.zip", "EBOOT.PBP"}:
            continue
        path = output_dir / name
        if not path.is_file():
            failures.append(f"missing {name}")
            continue
        actual = sha256(path)
        if actual != expected:
            failures.append(f"SHA-256 mismatch for {name}: {actual} (expected {expected})")
        else:
            print(f"ok {actual} {name}")
    if failures:
        for failure in failures:
            print(failure, file=sys.stderr)
        raise SystemExit(1)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    subparsers = parser.add_subparsers(dest="command", required=True)

    generate = subparsers.add_parser("generate", help="generate owned original fixtures")
    generate.add_argument("output_dir", type=Path)
    generate.add_argument("--gba", type=Path, help="path to LPSX greenswap.gba")
    generate.add_argument("--n64-smoke", type=Path, help="path to lpsx-n64 tools/smoke-rom.py")

    fetch = subparsers.add_parser("fetch", help="download or copy third-party fixtures")
    fetch.add_argument("output_dir", type=Path)

    check = subparsers.add_parser("verify", help="verify all fixture hashes")
    check.add_argument("output_dir", type=Path)

    arguments = parser.parse_args()
    if arguments.command == "generate":
        generate_owned(arguments.output_dir, arguments.gba, arguments.n64_smoke)
    elif arguments.command == "fetch":
        fetch_external(arguments.output_dir)
    else:
        verify(arguments.output_dir, external=True)


if __name__ == "__main__":
    main()
