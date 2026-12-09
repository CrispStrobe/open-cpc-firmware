#!/bin/sh
# Build build/cpc-firmware.rom (16 KiB lower ROM) with SDCC's Z80 tools.
set -eu
cd "$(dirname "$0")"
python3 -I tools/gen_tables.py
sdasz80 -plosgff -o build/firmware.rel src/firmware.s
sdldz80 -n -i build/firmware.ihx build/firmware.rel >/dev/null
makebin -s 16384 build/firmware.ihx build/cpc-firmware.rom
size=$(wc -c < build/cpc-firmware.rom | tr -d ' ')
[ "$size" = 16384 ] || { echo "unexpected ROM size $size" >&2; exit 1; }
echo "build/cpc-firmware.rom: $size bytes"
