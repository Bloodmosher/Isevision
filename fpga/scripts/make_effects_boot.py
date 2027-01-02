# Copyright (c) 2027 Isevision project
# SPDX-License-Identifier: MIT
# Author and contributors: Bloodmosher
"""Package the resident HPS service as a U-Boot legacy script image."""
from pathlib import Path
import struct
import zlib

ROOT = Path(__file__).resolve().parents[1]
script = (ROOT / 'boot/effects_video.cmd').read_bytes()
# A script image stores the script length and a terminating zero before its text.
payload = struct.pack('>II', len(script), 0) + script
# Legacy image header: magic, header CRC, timestamp, payload size, load/entry,
# payload CRC, OS/architecture/type/compression, and a fixed-size description.
# Timestamp zero makes regeneration deterministic. The header CRC is computed
# with its own field zeroed, then inserted in big-endian order.
header = struct.pack('>7I4B32s', 0x27051956, 0, 0, len(payload), 0, 0,
                     zlib.crc32(payload), 5, 2, 6, 0,
                     b'ISEVISION effects settings v4')
header = header[:4] + struct.pack('>I', zlib.crc32(header)) + header[8:]
assert zlib.crc32(header[:4] + bytes(4) + header[8:]) == struct.unpack('>I', header[4:8])[0]
output = ROOT / 'build/effects_boot'
output.mkdir(parents=True, exist_ok=True)
(output / 'u-boot.scr').write_bytes(header + payload)
print('Isevision framebuffer SD boot helper generated:', len(header + payload), 'bytes')
