#!/bin/sh
# Assemble the test fixtures into 16 KiB upper-ROM images in build/.
set -eu
cd "$(dirname "$0")/.."
mkdir -p build
for src in test/fixtures/*.s; do
    name=$(basename "$src" .s)
    sdasz80 -plosgff -o "build/$name.rel" "$src"
    sdldz80 -n -i "build/$name.ihx" "build/$name.rel" >/dev/null
    makebin -s 65536 "build/$name.ihx" "build/$name.full"
    tail -c 16384 "build/$name.full" > "build/$name.rom"
done
