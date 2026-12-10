#!/bin/sh
# Build build/cpc-firmware.rom (16 KiB lower ROM) with SDCC's Z80 tools.
set -eu
cd "$(dirname "$0")"
python3 -I tools/gen_tables.py
sdasz80 -plosgff -o build/firmware.rel src/firmware.s
sdldz80 -n -i build/firmware.ihx build/firmware.rel >/dev/null
makebin -s 16384 build/firmware.ihx build/cpc-firmware.rom
# the ROM is full: fail if two parts were assembled over the same bytes
python3 -I - build/firmware.ihx <<'PY'
import sys
seen = {}
for line in open(sys.argv[1]):
    b = bytes.fromhex(line.strip()[1:])
    if b[3] != 0:
        continue
    a = b[1] << 8 | b[2]
    for i in range(b[0]):
        assert a + i not in seen, f'ROM overlap at &{a + i:04X}'
        assert a + i < 0x4000, f'beyond the ROM at &{a + i:04X}'
        seen[a + i] = 1
print(f'ROM: {0x4000 - len(seen)} bytes free')
PY
size=$(wc -c < build/cpc-firmware.rom | tr -d ' ')
[ "$size" = 16384 ] || { echo "unexpected ROM size $size" >&2; exit 1; }
echo "build/cpc-firmware.rom: $size bytes"
