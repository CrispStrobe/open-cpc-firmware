# Open CPC firmware

A lower ROM (firmware) for the Amstrad CPC 6128, written for
[Brickwright](https://github.com/CrispStrobe/brickwright) from published
hardware and firmware-interface documentation. It contains no Amstrad or
Locomotive Software code, tables or fonts. With an open BASIC in an upper ROM
it is meant to give a CPC that needs no proprietary ROM at all.

Licensed BSD-3-Clause. The font is Brickwright's own (see `font/README.md`).

## Status

Milestone 2:

- boot: gate array, CRTC (25 text rows, screen at `&C000`), palette
- all three screen modes with the published screen layout: mode 0
  (160x200, 16 pens, 20 columns), mode 1 (320x200, 4 pens, 40 columns),
  mode 2 (640x200, 2 pens, 80 columns); pens are masked to the mode
- text in its own 8x8 font in a text pen on a text paper, inside a text
  window (TXT WIN ENABLE) that wraps and scrolls up and down; the cursor is
  validated just before a character is written, as documented, so a
  character in the last column does not force an empty line; the control
  codes 1, 2, 3, 4, 7, 8-13, 14, 15, 16, 30, 31 are obeyed (the others are
  consumed with their parameters and ignored); a cursor blob (TXT CUR ON /
  OFF, ENABLE / DISABLE, PLACE / REMOVE)
- SCR SET MODE clears the screen, resets the text window and homes the cursor
- keyboard matrix scan through the PPI and sound chip, with Shift; the
  interrupt scans every 1/50 s, so KM TEST KEY is cheap to poll (ESC is key
  66); KM READ CHAR returns `&FC` for ESC, as the documented key table has it
- 300 Hz interrupt time base
- graphics in every mode: points, Bresenham lines and GRA TEST in user
  coordinates (0..639 x 0..399, origin bottom left), absolute and relative
- sound: a queue of four waiting sounds per channel behind the one playing,
  run by the interrupt at 100 Hz: duration (or the length of the amplitude
  envelope, or that envelope repeated), amplitude envelopes (SOUND AMPL
  ENVELOPE; up to 5 sections of step count, step size, pause; a step count
  of 0 sets the volume), tone envelopes (SOUND TONE ENVELOPE; relative
  sections, `&F0+` absolute sections, repeating envelopes), noise (register
  6 and the mixer), hold and SOUND RELEASE, flush, SOUND CHECK, SOUND RESET.
  Not yet: rendezvous (the bits are ignored), hardware envelope sections
  (passed over), sound events, SOUND HOLD / CONTINUE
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
| TXT WIN ENABLE | `&BB66` |
| TXT GET WINDOW | `&BB69` |
| TXT CLEAR WINDOW | `&BB6C` |
| TXT SET COLUMN | `&BB6F` |
| TXT SET ROW | `&BB72` |
| TXT SET CURSOR | `&BB75` |
| TXT GET CURSOR | `&BB78` |
| TXT CUR ENABLE | `&BB7B` |
| TXT CUR DISABLE | `&BB7E` |
| TXT CUR ON | `&BB81` |
| TXT CUR OFF | `&BB84` |
| TXT PLACE CURSOR | `&BB8A` |
| TXT REMOVE CURSOR | `&BB8D` |
| TXT SET PEN | `&BB90` |
| TXT GET PEN | `&BB93` |
| TXT SET PAPER | `&BB96` |
| TXT GET PAPER | `&BB99` |
| GRA MOVE ABSOLUTE | `&BBC0` |
| GRA MOVE RELATIVE | `&BBC3` |
| GRA ASK CURSOR | `&BBC6` |
| GRA SET PEN | `&BBDE` |
| GRA GET PEN | `&BBE1` |
| GRA PLOT ABSOLUTE | `&BBEA` |
| GRA PLOT RELATIVE | `&BBED` |
| GRA TEST ABSOLUTE | `&BBF0` |
| GRA TEST RELATIVE | `&BBF3` |
| GRA LINE ABSOLUTE | `&BBF6` |
| GRA LINE RELATIVE | `&BBF9` |
| SCR SET MODE | `&BC0E` |
| SCR GET MODE | `&BC11` |
| SCR SET INK | `&BC32` |
| SCR SET BORDER | `&BC38` |
| SOUND RESET | `&BCA7` |
| SOUND QUEUE | `&BCAA` |
| SOUND CHECK | `&BCAD` |
| SOUND RELEASE | `&BCB3` |
| SOUND AMPL ENVELOPE | `&BCBC` |
| SOUND TONE ENVELOPE | `&BCBF` |
| SOUND A ADDRESS | `&BCC2` |
| SOUND T ADDRESS | `&BCC5` |
| KL TIME PLEASE | `&BD0D` |

Firmware RAM: `&B800-&BAFF` and `&BE00-&BEFF` (tone envelopes).

Brickwright extension: `&3FF0` is a host-call stub (a single `RET`). An
emulator host may trap it to serve a request block (files and the like);
without a host it just returns, and the caller sees the status it preset.

Next: break events (KM ARM BREAKS), an interrupt-driven key buffer,
sound rendezvous, hardware scrolling, more of the jumpblock.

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
