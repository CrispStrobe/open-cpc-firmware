# Open CPC firmware

A lower ROM (firmware) for the Amstrad CPC 6128, written for
[Brickwright](https://github.com/CrispStrobe/brickwright) from published
hardware and firmware-interface documentation. It contains no Amstrad or
Locomotive Software code, tables or fonts. With an open BASIC in an upper ROM
it is meant to give a CPC that needs no proprietary ROM at all.

Licensed BSD-3-Clause. The font is Brickwright's own (see `font/README.md`).

## Status

Milestone 0:

- boot: gate array, CRTC (40x25 text, screen at `&C000`), palette
- mode 1 text output in its own 8x8 font, with scrolling
- keyboard matrix scan through the PPI and sound chip, with Shift
- jumpblock at the documented addresses for the implemented entries; every
  other entry returns immediately

| Entry | Address |
|---|---|
| KM WAIT CHAR | `&BB06` |
| KM READ CHAR | `&BB09` |
| TXT OUTPUT | `&BB5A` |
| TXT WR CHAR | `&BB5D` |
| TXT CLEAR WINDOW | `&BB6C` |
| TXT SET CURSOR | `&BB75` |
| SCR SET MODE | `&BC0E` |
| SCR SET INK | `&BC32` |
| SCR SET BORDER | `&BC38` |

Next: interrupts and a frame counter, graphics (GRA), sound, upper-ROM calls
for a BASIC in slot 0, then CrispBASIC CPC (a BBCZ80 port) booting on top.

## Build and test

Needs SDCC (`sdasz80`, `sdldz80`, `makebin`) and Python 3.

```sh
./build.sh                       # build/cpc-firmware.rom (16 KiB)
BW_CHIPS=/path/to/chips/dist/web node --test test/
```

The tests boot the ROM on the [floooh/chips](https://github.com/floooh/chips)
CPC 6128 core as built in
[CrispStrobe/chips](https://github.com/CrispStrobe/chips/tree/bw-web)
(`dist/web`). No Amstrad ROM is involved.

## Clean-room rules

See [PROVENANCE.md](PROVENANCE.md).
