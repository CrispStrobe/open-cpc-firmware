# Open CPC firmware

A lower ROM (firmware) for the Amstrad CPC 6128, written for
[Brickwright](https://github.com/CrispStrobe/brickwright) from published
hardware and firmware-interface documentation. It contains no Amstrad or
Locomotive Software code, tables or fonts. With an open BASIC in an upper ROM
it is meant to give a CPC that needs no proprietary ROM at all.

Licensed BSD-3-Clause. The font is Brickwright's own (see `font/README.md`).

## Status

Milestone 1:

- boot: gate array, CRTC (40x25 text, screen at `&C000`), palette
- mode 1 text output in its own 8x8 font, with scrolling, in a text pen
  on a text paper (clearing and scrolling fill with the paper ink)
- keyboard matrix scan through the PPI and sound chip, with Shift
- 300 Hz interrupt time base
- mode 1 graphics: points and Bresenham lines in user coordinates
  (0..639 x 0..399, origin bottom left)
- a foreground ROM in upper slot 0 (type byte 0 at `&C000`, JP at `&C006`)
  starts at boot; firmware routines switch the upper ROM out while they read
  screen memory
- jumpblock at the documented addresses for the implemented entries; every
  other entry returns immediately

| Entry | Address |
|---|---|
| KM WAIT CHAR | `&BB06` |
| KM READ CHAR | `&BB09` |
| KM TEST KEY | `&BB1E` |
| TXT OUTPUT | `&BB5A` |
| TXT WR CHAR | `&BB5D` |
| TXT CLEAR WINDOW | `&BB6C` |
| TXT SET CURSOR | `&BB75` |
| TXT GET CURSOR | `&BB78` |
| TXT SET PEN | `&BB90` (mode 1 pens 0..3) |
| TXT SET PAPER | `&BB96` (mode 1 pens 0..3) |
| GRA MOVE ABSOLUTE | `&BBC0` |
| GRA SET PEN | `&BBDE` |
| GRA PLOT ABSOLUTE | `&BBEA` |
| GRA LINE ABSOLUTE | `&BBF6` |
| SCR SET MODE | `&BC0E` |
| SCR SET INK | `&BC32` |
| SCR SET BORDER | `&BC38` |
| SOUND QUEUE | `&BCAA` (tones on A/B/C with volume and duration; envelopes and noise not yet) |
| KL TIME PLEASE | `&BD0D` |

Brickwright extension: `&3FF0` is a host-call stub (a single `RET`). An
emulator host may trap it to serve a request block (files and the like);
without a host it just returns, and the caller sees the status it preset.

Next: envelopes and noise, an interrupt-driven key buffer, more of the
jumpblock.

## Build and test

Needs SDCC (`sdasz80`, `sdldz80`, `makebin`) and Python 3.

```sh
./build.sh                       # build/cpc-firmware.rom (16 KiB)
./test/build-fixtures.sh         # test upper ROMs in build/
BW_CHIPS=/path/to/chips/dist/web node --test test/*.test.mjs
```

The tests boot the ROM on the [floooh/chips](https://github.com/floooh/chips)
CPC 6128 core as built in
[CrispStrobe/chips](https://github.com/CrispStrobe/chips/tree/bw-web)
(`dist/web`). No Amstrad ROM is involved.

## Clean-room rules

See [PROVENANCE.md](PROVENANCE.md).
