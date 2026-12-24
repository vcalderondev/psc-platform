"""Build a bounded entry probe for the exact instrumented v5 Image."""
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

image = Path("/Image").read_bytes()
assert sha256(image).hexdigest() == "f2aadccff127fa1790c123e9ce3fbbc8fae0805c18c8060bd03187f5ca7f690b"
Path("header.bin").write_bytes(image[:64])
Path("cache.bin").write_bytes(image[0x21f80:0x21fe0])
head = bytearray(image[0x866000:0x878040])
# Branch to the diagnostic return path after preserve_boot_args, before SP changes.
head[0xc4:0xc8] = pack("<I", 0xd61f0360)  # br x27
Path("head.bin").write_bytes(head)
loader = Path("/kernel/mainline/rockman-entry64.S").read_text()
Path("copy.inc").write_text(loader.split("_start:\n", 1)[1].split("\tbr\tx9", 1)[0])
