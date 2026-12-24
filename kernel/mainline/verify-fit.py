"""Verify the contents and memory layout of the diagnostic FIT offline."""

import hashlib
from pathlib import Path
import struct
import subprocess
import sys
import tempfile

artifacts = Path(sys.argv[1])
fit = Path(sys.argv[2])


def property_value(node, name, value_type):
    return subprocess.check_output(
        ["fdtget", "-t", value_type, str(fit), node, name], text=True
    ).split()


def require(condition, message):
    if not condition:
        sys.exit(message)


require(fit.stat().st_size <= 8 * 1024 * 1024, "FIT exceeds BOOTIMG capacity")
kernel = (artifacts / "Image").read_bytes()
require(kernel[56:60] == b"ARM\x64", "Missing AArch64 Image magic")
offset, memory_size = struct.unpack_from("<QQ", kernel, 8)
regions = []
with tempfile.TemporaryDirectory() as temporary:
    for index, (kind, filename, config_key) in enumerate((
        ("kernel", "Image", "kernel"),
        ("fdt", "mt8167-sony-rockman.dtb", "fdt"),
        ("ramdisk", "diagnostic.cpio", "ramdisk"),
    )):
        name = f"{kind}@1"
        node = f"/images/{name}"
        require(property_value("/configurations/conf@1", config_key, "s") == [name],
                f"Wrong FIT configuration for {kind}")
        require(property_value(node, "arch", "s") == ["arm64"], f"Wrong {kind} architecture")
        load = int(property_value(node, "load", "x")[0], 16)
        extracted = Path(temporary) / kind
        subprocess.run(
            ["dumpimage", "-T", "flat_dt", "-p", str(index), "-o", str(extracted), str(fit)],
            check=True, stdout=subprocess.DEVNULL,
        )
        payload = extracted.read_bytes()
        digest = bytes(int(x, 16) for x in property_value(f"{node}/hash@1", "value", "bx"))
        require(digest == hashlib.sha256(payload).digest(), f"Invalid {kind} hash")
        if kind == "kernel":
            require(payload[:4] == bytes.fromhex("02214c18"), "Missing legacy LZ4 header")
            require(payload[-4:] == struct.pack("<I", len(kernel)), "Wrong LZ4 size trailer")
            extracted.write_bytes(payload[:-4])
            payload = subprocess.check_output(["lz4", "-dcq", str(extracted)])
            require((load - offset) % 0x200000 == 0, "Misaligned AArch64 load address")
            require(int(property_value(node, "entry", "x")[0], 16) == load,
                    "Kernel entry differs from load address")
        require(payload == (artifacts / filename).read_bytes(), f"Unexpected {kind} payload")
        size = max(len(payload), memory_size) if kind == "kernel" else len(payload)
        regions.append((load, load + size))

for start, end in regions:
    require(0x40000000 <= start < end <= 0x43000000, "Payload outside usable RAM")
for left, right in zip(sorted(regions), sorted(regions)[1:]):
    require(left[1] <= right[0], "FIT memory regions overlap")
print("FIT hashes, payloads, and AArch64 memory layout verified")
