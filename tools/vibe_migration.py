#!/usr/bin/env python3
"""Package only the four non-user-data segments for a legacy Vibe USB migration."""
from pathlib import Path
import hashlib
import sys
import zipfile
from verify_firmware import parse_partition_table, parse_flash_args

SEGMENTS = {
    "bootloader/bootloader.bin": 0,
    "partition_table/partition-table.bin": 0x8000,
    "FoloToy-AI-Passport.bin": 0x10000,
    "ota_data_initial.bin": 0x350000,
}
LAYOUT = [
    ("nvs", 1, 2, 0x9000, 0x6000),
    ("phy_init", 1, 1, 0xf000, 0x1000),
    ("ota_0", 0, 16, 0x10000, 0x340000),
    ("otadata", 1, 0, 0x350000, 0x2000),
    ("ota_1", 0, 17, 0x360000, 0x340000),
]


def package(root: Path, destination: Path) -> None:
    args = (root / "flash_args").read_text()
    if parse_flash_args(args) != SEGMENTS:
        raise ValueError("Unexpected Vibe flash targets")
    images = {name: (root / name).read_bytes() for name in SEGMENTS}
    parts, signed_table = parse_partition_table(images["partition_table/partition-table.bin"])
    if not signed_table or [(p.label, p.kind, p.subtype, p.offset, p.size) for p in parts] != LAYOUT:
        raise ValueError("Incompatible Vibe layout")
    merged = (root / "FoloToy-AI-Passport-full.bin").read_bytes()
    if len(merged) != 0x352000 or images["ota_data_initial.bin"] != bytes([255])*8192:
        raise ValueError("Invalid initial OTA state or merged size")
    for name, addr in SEGMENTS.items():
        b = images[name]
        if not b or merged[addr:addr+len(b)] != b or addr+len(b) > {0:0x8000, 0x8000:0x9000, 0x10000:0x350000, 0x350000:0x352000}[addr]:
            raise ValueError(f"Unsafe segment {name}")
    images["flash_args"] = ("--flash_mode dio --flash_freq 80m --flash_size keep\n" +
        "".join(f"0x{offset:x} {name}\n" for name,offset in SEGMENTS.items())).encode()
    images["SHA256SUMS.txt"] = "".join(f"{hashlib.sha256(b).hexdigest()}  {name}\n" for name,b in images.items()).encode()
    with zipfile.ZipFile(destination,"w",zipfile.ZIP_DEFLATED) as archive:
        for name,b in images.items():
            archive.writestr(name,b)


if __name__ == "__main__":
    package(Path(sys.argv[1]),Path(sys.argv[2]))
