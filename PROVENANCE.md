# Provenance

This firmware is an independent implementation. Every routine is written from
documented behaviour and checked by black-box tests.

## Allowed sources

- Published descriptions of the firmware interface: jumpblock addresses, entry
  and exit conditions, and observable effects (for example the SOFT 968
  firmware manual's interface descriptions, and CPC technical documentation
  of the same kind).
- Published hardware documentation: gate array, CRTC, PPI, sound chip, the
  keyboard matrix and the screen memory layout.
- The behaviour of the [floooh/chips](https://github.com/floooh/chips)
  emulator (zlib) and black-box observation of programs.

The maths pack's arithmetic core (`src/maths_core.s`) is taken from
CrispBASIC Compact's `compact/src/z80/fp_z80.s` (CrispStrobe/crispbasic,
BSD-3-Clause, same author), itself written from the published 5-byte real
format; its constants are computed from exact values by `tools/gen_tables.py`.
Return conventions the published descriptions leave open (for example the
sign in B after REAL TO BINARY) were taken from black-box observation of the
original firmware's results in the conformance harness.

## Not allowed

- Disassemblies, listings or dumps of the Amstrad firmware, Locomotive BASIC or
  AMSDOS ROMs, and projects derived from them, including the BASIC5 `lowrom`
  (its author states it reused original methods and tables), firmware
  disassembly repositories and decompilations.
- Copying tables, constants, fonts or code from any ROM image.

Facts that the hardware fixes (CRTC register values for the standard screen,
port numbers, the colour table, jumpblock addresses) are interface
requirements and are used as such.

## Checks

A similarity audit compares the built ROM with the original firmware (long
identical byte runs, opcode sequences) on a maintainer's machine. The original
ROMs are never added to this repository. Results are recorded below.

| Date | ROM commit | Result |
|---|---|---|
| | | not yet run |
