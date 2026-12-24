"""Extract the Linux 7.4 primary entry through creation of the initial idmap."""
from hashlib import sha256
from pathlib import Path
from struct import pack
import sys

if sys.argv[1:] == ["pack"]:
    symbols = {name: int(addr, 16) for addr, kind, name in
               (line.split() for line in Path("symbols").read_text().splitlines())}
    entry = symbols["entry64"]
    assert entry - symbols["record"] == 64 and entry - symbols["saved"] == 80
    assert symbols["back"] == entry - 40
    orig = Path("original").read_bytes()
    assert sha256(orig).hexdigest() == "300271d3bb282e41aac264fadd1e5f4d568e4f8789fc22b1c66e6f1a09c47432"
    assert len(orig) + 0x40008000 == symbols["_start"]
    stage = pack("<I", 0xeb000000 + len(orig)//4 - 2) + orig[4:] + Path("probe.bin").read_bytes()
    Path("stage").write_bytes(stage + bytes(12720876 - len(stage)))
    sys.exit()

from struct import unpack_from

image = Path("Image").read_bytes()
assert b"Linux version 7.4" in image and image[56:60] == b"ARM\x64"
assert "CONFIG_ARM64_4K_PAGES=y" in Path(".config").read_text()
base = 0x41000000
symbols = {}
for line in Path("System.map").read_text().splitlines():
    fields = line.split()
    if len(fields) >= 3:
        symbols[fields[2]] = int(fields[0],16)


def offset(name):
    return symbols[name] - symbols["_text"]


def call_target(pc, opcode=0x94000000):
    inst = unpack_from("<I",image,pc)[0]
    assert inst & 0xfc000000 == opcode, hex(pc)
    return pc + ((inst & 0x3ffffff) ^ 0x2000000) * 4 - 0x8000000


primary = offset("primary_entry")
assert call_target(4,0x14000000) == primary
assert call_target(primary) == offset("record_mmu_state")
assert call_target(primary+4) == offset("preserve_boot_args")
assert call_target(primary+28) == offset("__pi_create_init_idmap")
ret = primary + 32
assert unpack_from("<I",image,ret)[0] & 0xff00001f == 0xb5000013
layout = dict(TABLE_BASE="__pi_init_idmap_pg_dir", TABLE_END="__pi_init_idmap_pg_end",
              TEXT_START="_stext", IMAGE_END="_end", BOOT_ARGS="boot_args",
              EARLY_STACK="early_init_stack")
lo = primary & ~4095
hi = offset("__initdata_begin")
cache = offset("dcache_inval_poc") & ~4095
assert 0 < cache < cache+8192 < lo < hi <= len(image)
assert hi == offset("__pi_init_idmap_pg_dir")
assert hi < offset("__pi_init_idmap_pg_end") < offset("early_init_stack") <= offset("_end") <= 0x1000000
assert hi < offset("boot_args") < offset("_end") - 32
for name in ("record_mmu_state","preserve_boot_args","__pi_create_init_idmap","__pi_map_range"):
    assert lo <= offset(name) < hi, name
Path("layout.inc").write_text("".join(f".equ {key}, {base+offset(value):#x}\n" for key,value in layout.items()))
rows = []
for name,start,stop in (("header",0,64),("cache",cache,cache+8192),("head",lo,hi)):
    data = bytearray(image[start:stop])
    if name == "head":
        data[ret-start:ret-start+4] = pack("<I",0xd61f0360)  # br x27
    Path(name+".bin").write_bytes(data)
    rows.append(f".word {name} - ., {base+start:#x}, {len(data)}\n")
Path("rows.inc").write_text("".join(rows))
loader = Path("/kernel/mainline/rockman-entry64.S").read_text()
Path("copy.inc").write_text(loader.split("_start:\n",1)[1].split("\tbr\tx9",1)[0])
print(f"primary={base+primary:#x} return={base+ret:#x}")
