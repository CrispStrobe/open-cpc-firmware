# Open CPC firmware

A lower ROM (firmware) for the Amstrad CPC 6128, written for
[Brickwright](https://github.com/CrispStrobe/brickwright) from published
hardware and firmware-interface documentation. It contains no Amstrad or
Locomotive Software code, tables or fonts. With an open BASIC in an upper ROM
it is meant to give a CPC that needs no proprietary ROM at all.

Licensed BSD-3-Clause. The font is Brickwright's own (see `font/README.md`).

Two ROMs: `build/cpc-firmware.rom`, the lower ROM, and `build/cpc-ext.rom`, an
extension ROM for **upper ROM slot 7** (where a 6128 has AMSDOS). The lower
ROM's 16 KiB do not hold the whole jumpblock; the extension ROM is a
background ROM with the 664/6128 maths table, the key expansions and the rest
of the Screen Pack. A foreground program starts it with **KL ROM WALK** (or KL
INIT BACK 7), as it starts AMSDOS on a 6128; its initialisation then points
each of its jumpblock entries at itself the way AMSDOS takes over the cassette
entries: RST 3 (FAR CALL) and the address of a far address it keeps at
`&BE80-&BEFF` (in the jumpblock an RST 3 jumps, so the routine returns to the
caller). It takes no memory from the pool, so HIMEM stays where it is. Without
it, those entries return at once, as other unimplemented ones do.

## Status

Milestone 3:

- boot: gate array, CRTC (25 text rows, screen at `&C000`), the documented
  start-up inks (inks 14 and 15 flash)
- all three screen modes with the published screen layout: mode 0
  (160x200, 16 pens, 20 columns), mode 1 (320x200, 4 pens, 40 columns),
  mode 2 (640x200, 2 pens, 80 columns); pens are masked to the mode
- text in its own 8x8 font in a text pen on a text paper, inside a text
  window (TXT WIN ENABLE) that wraps and scrolls up and down; the cursor is
  validated (brought into the window, scrolling it) just before a character
  is written and before the cursor-moving control codes act, as documented,
  so a character in the last column leaves the cursor one past it and a line
  feed on the last line scrolls only when something follows; a roll count
  for each stream (TXT GET CURSOR); a cursor blob
  (TXT CUR ON / OFF, ENABLE / DISABLE, PLACE / REMOVE); an opaque or
  transparent background (TXT SET BACK)
- control codes 0-6, 8-26, 28-31 are obeyed (0 brings the cursor into the
  window; 5 prints at the graphics cursor; 6 and 21 enable and disable the
  VDU; 17-20 clear to/from the cursor; 22 transparency; 23 the graphics
  write mode; 24 swaps pen and paper; 25 sets a character matrix; 26 a
  window; 28 an ink; 29 the border); 7 and 27 are consumed and ignored.
  They are dispatched through the documented control code table in RAM
  (TXT GET CONTROLS: parameter count, bit 7 = not obeyed while the VDU is
  disabled, routine address; a replaced routine is entered with A = C = the
  last character, B = the characters received, HL = the buffer, the code
  first; TXT RESET puts it back)
- eight text streams (TXT STR SELECT), each with its own window, cursor,
  pen, paper, cursor flags, background mode and graphic-character mode
- user-defined characters: a matrix table in RAM (TXT SET M TABLE, filled
  with the current matrices), TXT SET MATRIX / GET MATRIX / GET M TABLE
- TXT RD CHAR: the character at the cursor read back from the screen
  (pixels that differ from the paper, compared with the user table, then the
  font, then both again with the cell inverted; carry clear and A = 0 if
  none matches)
- characters at the graphics cursor: GRA WR CHAR, and TXT SET GRAPHIC
  (every character, control codes included, goes there), with GRA SET BACK
- SCR SET MODE clears the screen, resets every stream's window to the whole
  screen and homes its cursor, resets the graphics window and moves the
  graphics cursor to the origin
- keyboard matrix scan through the PPI and sound chip, with Shift; the
  interrupt scans every 1/50 s, so KM TEST KEY is cheap to poll (ESC is key
  66), and reports a key that went down since it was last asked about that
  key once even if it is up again, so a short tap (a front end's ESC button)
  is not lost between two polls (KM WAIT CHAR, which reads typed input,
  forgets them); the interrupt also puts every key that went down in a 16-character key buffer, one
  scan later, as its character with Shift if either scan saw Shift down (a
  Shift the matrix shows a scan after the key still applies), which KM READ
  CHAR / WAIT CHAR / READ KEY / WAIT KEY take from, so keys typed while a program is
  busy are not lost (no auto-repeat yet); the key translation tables
  (normal, shifted, with Control) and the repeat table start as the
  published defaults: ESC `&FC`, the cursor keys `&F0-&FB`, COPY `&E0`,
  the keypad the expansion tokens `&80-&8C`, CAPS LOCK `&FD` (and, with
  Control, shift lock `&FE`; both toggle the locks of KM GET STATE, caps
  lock gives capitals); ESC with break armed also puts the break marker
  `&EF` in the buffer and kicks the break event (KM ARM BREAK, KM BREAK
  EVENT); KM FLUSH, KM RESET and KM INITIALISE empty
  the buffer (and forget unreported taps); KM GET JOYSTICK (matrix columns 9 and 6)
- 300 Hz interrupt time base; MC WAIT FLYBACK (frame flyback on PPI port B)
- inks with two colours that flash (SCR SET INK, SCR SET BORDER with B and
  C; SCR SET FLASHING, default 10/50 s each), SCR GET INK / GET BORDER /
  GET FLASHING
- graphics in every mode in user coordinates (640x400, relative to a
  graphics origin, GRA SET ORIGIN): points, Bresenham lines (drawn from the
  end with the smaller coordinate along the longer axis, so a line is the
  same points given either way round; a line inside the graphics window
  steps its screen address and pixel mask from point to point, faster than
  the original; the line mask starts there; 0 bits
  of the mask plot the graphics paper unless the background is
  transparent), GRA TEST, absolute and relative; a graphics window (GRA WIN WIDTH, widened to whole
  screen bytes, and GRA WIN HEIGHT) that clips everything drawn, where
  GRA TEST reads the graphics paper outside it; graphics paper and GRA CLEAR
  WINDOW; write modes fill, XOR, AND, OR (SCR ACCESS)
- GRA FILL (as on the 664/6128): fills the 4-connected area around the
  graphics cursor of pixels in neither the graphics pen nor the fill pen,
  inside the graphics window, with a span fill whose seeds live in the
  caller's buffer (3 bytes each; carry clear if it ran out); whole bytes of
  the start pixel's colour are filled a byte at a time (the full mode 1
  screen in about 2.5 s)
- sound: a queue of four waiting sounds per channel behind the one playing,
  run by the interrupt at 100 Hz: duration (or the length of the amplitude
  envelope, or that envelope repeated), amplitude envelopes (SOUND AMPL
  ENVELOPE; up to 5 sections of step count, step size, pause; a step count
  of 0 sets the volume), tone envelopes (SOUND TONE ENVELOPE; relative
  sections, `&F0+` absolute sections, repeating envelopes), noise (register
  6 and the mixer), hold and SOUND RELEASE, rendezvous (channel byte bits
  3-5: a sound waits at the head of its queue until every channel it names
  has a sound at its head naming it back, then they start together), flush,
  SOUND CHECK, SOUND RESET, SOUND HOLD / SOUND CONTINUE, SOUND ARM EVENT
  (the event kicked once when the channel's queue has room: at once if it
  has now). Not yet: hardware envelope sections (passed over)
- a foreground ROM in upper slot 0 (type byte 0 at `&C000`, JP at `&C006`)
  starts at boot as documented: upper ROM selected and on, lower ROM off,
  SP = `&C000`, BC = `&B0FF` (highest usable byte), DE = `&0040` and HL =
  `&ABFF` (the memory pool); `&AC00-&B0FF` is the program's static area
- the 6128 memory map and the kernel's ROM handling: the main jumpblock is
  made of LOW JUMPs (RST 1: the lower ROM on and the upper ROM off while a
  routine runs, the previous state put back when it returns; SOUND AMPL /
  TONE ENVELOPE leave the upper ROM alone, as their blocks may lie in ROM);
  the low kernel jumpblock `&0000-&003F` is copied to RAM (RESET ENTRY, LOW
  JUMP, KL LOW PCHL, PCBC / PCDE / PCHL INSTRUCTION, RAM LAM, the interrupt
  entry, which turns the lower ROM on for the handler; SIDE CALL, FAR CALL
  and FIRM JUMP are not provided: they step over their inline address and
  return); the high kernel jumpblock at `&B900` (KL U ROM ENABLE / DISABLE,
  KL L ROM ENABLE / DISABLE, KL ROM RESTORE, KL ROM SELECT, KL CURR
  SELECTION, KL PROBE ROM, KL ROM DESELECT, KL LDIR, KL LDDR, KL POLL
  SYNCHRONOUS (no event queue yet: carry false), KL SCAN NEEDED) runs from
  RAM in any ROM state
- the resets BASIC programs call: SCR RESET (start-up inks, flashing,
  write mode), SCR INITIALISE (that, then mode 1), TXT RESET / TXT
  INITIALISE (every stream back to its start-up state), GRA RESET / GRA
  INITIALISE (origin, window, pen, paper), KM RESET / KM INITIALISE (no keys
  waiting), MC JUMP RESTORE (the jumpblock put back); TXT INVERSE; KM WAIT
  KEY / KM READ KEY (WAIT / READ CHAR without the expansions);
  KM ARM BREAK / DISARM BREAK / BREAK EVENT (an express synchronous break
  event); MC SET MODE
  (gate array only) and MC SET INKS (17 hardware colours, border first);
  the cassette entries CAS INITIALISE, CAS NOISY, CAS START / STOP MOTOR
  return harmlessly (motor: carry set, A = 0, it was off); there is no
  tape, so CAS READ and CAS CHECK run the motor until ESC and CAS WRITE
  stops at once, all with the break exit (carry false, zero true, A = 0)
- the indirections TXT DRAW / UNDRAW CURSOR (each inverts the cursor's
  cell), TXT WRITE CHAR, TXT UNWRITE, TXT OUT ACTION (TXT OUTPUT goes
  through it), GRA PLOT, GRA TEST, GRA LINE, SCR READ / WRITE / MODE CLEAR,
  KM TEST KEY, MC WAIT PRINTER, KM SCAN KEYS
- lines are clipped: a line with both ends beyond one window edge draws
  nothing, and long lines are drawn in halves, so far-off coordinates never
  wrap; every entry returns whatever registers a BASIC CALL leaves (except
  the ones that wait for a key)
- in the extension ROM: the maths table of the 664/6128 (`&BD61-&BDB5`):
  conversions between reals and integers, REAL ADD / REVERSE SUB / MULT /
  DIV / COMPARE, REAL TIMES 10 A, SET ANGLE MODE and REAL SQR / POWER / LOG /
  LOG10 / EXP / SIN / COS / TAN / ARCTAN, REAL RND, MOVE, NEG, SGN, PI, on the
  5-byte real; errors return carry false. The arithmetic core comes from
  CrispBASIC Compact (same author, BSD-3); the functions use argument
  reduction and short series with constants generated from exact values
  (`tools/gen_tables.py`). REAL ADD / REVERSE SUB / MULT / DIV and REAL SQR
  are correctly rounded (to nearest, ties to even: a guard byte and a sticky
  bit in the sum and the product, an exact integer square root); the
  functions carry no systematic bias and agree with the exact values to
  within about 1 unit in the last place (POWER, through exp(y ln x), to
  within a few; the original's are within about 30; `docs/CONFORMANCE.md`
  lists both)
- in the extension ROM: key expansions (KM SET / GET EXPAND, KM EXP BUFFER
  with the default strings of Appendix IV in a 107-byte buffer; the lower
  ROM's KM READ CHAR and KM WAIT CHAR then give an expansion token's string a
  character at a time; a character KM CHAR RETURN put back is not expanded;
  without the extension ROM tokens come through as they are) and the rest of the
  Screen Pack (SCR FILL BOX, FLOOD BOX, UNPACK, REPACK, PIXELS, HORIZONTAL,
  VERTICAL, on the documented entries)
- hardware scrolling: SCR SET OFFSET, SCR SET BASE, SCR GET LOCATION, SCR
  SET POSITION, SCR HW ROLL (the offset by a row, the new row filled), SCR SW
  ROLL, SCR CHAR INVERT, and the SCR READ / SCR WRITE indirections; every
  screen address (text, cursor, graphics, fill, windows, SCR CHAR / DOT
  POSITION, NEXT / PREV BYTE / LINE) takes the screen's base and offset,
  rounding within each 2 KiB block. SCR SET MODE and SCR CLEAR set the offset
  back to 0. (Text scrolls by copying; the offset only moves when a program
  moves it.)
- events: event blocks (KL INIT EVENT, KL EVENT, KL DISARM EVENT), the frame
  flyback, fast ticker and ticker lists, asynchronous events (express ones in
  the interrupt, normal ones as it ends) and the synchronous event queue by
  priority (KL NEXT SYNC / DO SYNC / DONE SYNC, KL POLL SYNCHRONOUS, KL EVENT
  DISABLE / ENABLE, KL DEL SYNCHRONOUS, KL SYNC RESET), KL CHOKE OFF; far and
  side calls (FAR CALL, KL FAR PCHL, KL FAR ICALL, SIDE CALL, KL SIDE PCHL);
  RSXs and background ROMs (KL LOG EXT; KL ROM WALK and KL INIT BACK start
  the background ROMs in slots 0-15, which may take memory; KL FIND COMMAND
  searches the RSXs, then those ROMs' command tables; not the foreground
  ROMs)
- the key translation tables in RAM (KM SET / GET TRANSLATE, SHIFT,
  CONTROL; Control with a letter gives codes 1-26) and repeat flags (KM SET
  / GET REPEAT; no auto-repeat yet); TXT SWAP STREAMS; the printer (MC PRINT
  CHAR with MC PRINT TRANSLATION, MC BUSY / SEND / RESET PRINTER, the MC WAIT
  PRINTER indirection)
- dashed lines: GRA SET LINE MASK, GRA SET FIRST, GRA DEFAULT; the
  cassette motor (CAS START / STOP / RESTORE MOTOR on PPI port C bit 4, kept
  through the keyboard scans), CAS INITIALISE
- characters 128-159 (the 2 x 2 blocks and the lines from the centre) are
  drawn, not stored, which leaves room in the 16 KiB ROM; `build.sh` fails if
  two parts of the ROM overlap and prints the bytes left
- jumpblock at the documented addresses for the implemented entries; every
  other entry returns immediately (data blocks passed to an entry must lie in
  the central 32K of RAM, as documented: the jumpblock turns the upper ROM off)

| Entry | Address |
|---|---|
| KM INITIALISE | `&BB00` |
| KM RESET | `&BB03` |
| KM WAIT CHAR | `&BB06` |
| KM READ CHAR | `&BB09` |
| KM WAIT KEY | `&BB18` |
| KM READ KEY | `&BB1B` |
| KM TEST KEY | `&BB1E` |
| KM GET JOYSTICK | `&BB24` |
| KM ARM BREAK | `&BB45` |
| KM DISARM BREAK | `&BB48` |
| TXT INITIALISE | `&BB4E` |
| TXT RESET | `&BB51` |
| TXT OUTPUT | `&BB5A` |
| TXT WR CHAR | `&BB5D` |
| TXT RD CHAR | `&BB60` |
| TXT SET GRAPHIC | `&BB63` |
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
| TXT INVERSE | `&BB9C` |
| TXT SET BACK | `&BB9F` |
| TXT GET MATRIX | `&BBA5` |
| TXT SET MATRIX | `&BBA8` |
| TXT SET M TABLE | `&BBAB` |
| TXT GET M TABLE | `&BBAE` |
| TXT STR SELECT | `&BBB4` |
| GRA INITIALISE | `&BBBA` |
| GRA RESET | `&BBBD` |
| GRA MOVE ABSOLUTE | `&BBC0` |
| GRA MOVE RELATIVE | `&BBC3` |
| GRA ASK CURSOR | `&BBC6` |
| GRA SET ORIGIN | `&BBC9` |
| GRA GET ORIGIN | `&BBCC` |
| GRA WIN WIDTH | `&BBCF` |
| GRA WIN HEIGHT | `&BBD2` |
| GRA GET W WIDTH | `&BBD5` |
| GRA GET W HEIGHT | `&BBD8` |
| GRA CLEAR WINDOW | `&BBDB` |
| GRA SET PEN | `&BBDE` |
| GRA GET PEN | `&BBE1` |
| GRA SET PAPER | `&BBE4` |
| GRA GET PAPER | `&BBE7` |
| GRA PLOT ABSOLUTE | `&BBEA` |
| GRA PLOT RELATIVE | `&BBED` |
| GRA TEST ABSOLUTE | `&BBF0` |
| GRA TEST RELATIVE | `&BBF3` |
| GRA LINE ABSOLUTE | `&BBF6` |
| GRA LINE RELATIVE | `&BBF9` |
| GRA WR CHAR | `&BBFC` |
| SCR INITIALISE | `&BBFF` |
| SCR RESET | `&BC02` |
| SCR SET MODE | `&BC0E` |
| SCR GET MODE | `&BC11` |
| SCR SET INK | `&BC32` |
| SCR GET INK | `&BC35` |
| SCR SET BORDER | `&BC38` |
| SCR GET BORDER | `&BC3B` |
| SCR SET FLASHING | `&BC3E` |
| SCR GET FLASHING | `&BC41` |
| SCR ACCESS | `&BC59` |
| CAS INITIALISE | `&BC65` |
| CAS NOISY | `&BC6B` |
| CAS START MOTOR | `&BC6E` |
| CAS STOP MOTOR | `&BC71` |
| SOUND RESET | `&BCA7` |
| SOUND QUEUE | `&BCAA` |
| SOUND CHECK | `&BCAD` |
| SOUND RELEASE | `&BCB3` |
| SOUND HOLD | `&BCB6` |
| SOUND CONTINUE | `&BCB9` |
| SOUND AMPL ENVELOPE | `&BCBC` |
| SOUND TONE ENVELOPE | `&BCBF` |
| SOUND A ADDRESS | `&BCC2` |
| SOUND T ADDRESS | `&BCC5` |
| KL TIME PLEASE | `&BD0D` |
| MC WAIT FLYBACK | `&BD19` |
| MC SET MODE | `&BD1C` |
| MC SET INKS | `&BD25` |
| MC JUMP RESTORE | `&BD37` |
| KM FLUSH | `&BD3D` |
| GRA SET BACK | `&BD46` |
| GRA FILL | `&BD52` |

Memory map (the CPC 6128's published one):

| RAM | use |
|---|---|
| `&0000-&003F` | low kernel jumpblock (a copy of the ROM's) |
| `&0040-&ABFF` | memory pool, handed to the foreground program |
| `&AC00-&B0FF` | the foreground program's static variables |
| `&B100-&B8FF` | firmware variables, and more kernel RAM routines at `&B600` |
| `&B900-&BAFF` | high kernel jumpblock and its RAM routines, then the key translation tables (`&BA06`) |
| `&BB00-&BDCC` | main jumpblock (LOW JUMPs) |
| `&BDCD-&BDF6` | indirections (JPs) |
| `&BE00-&BEFF` | the extension ROM's RAM: expansion buffer, far addresses |
| `&BF00-&BFFF` | machine stack (SP = `&C000` at entry) |

Locomotive BASIC on a 6128 reserves the character matrices for `SYMBOL AFTER
240` (`&AB80-&ABFF`) from the top of the pool and shows HIMEM `&AB7F`; with
AMSDOS (a background ROM that takes `&500` bytes more) it is `&A67B`. This
firmware has no disc ROM, so a BASIC on it has the `&AB7F` of a 6128 without
one. A user character table (TXT SET M TABLE) and the GRA FILL buffer are the
caller's RAM.

Files: CAS IN OPEN / CLOSE / ABANDON / CHAR / DIRECT, CAS RETURN, CAS TEST
EOF, CAS OUT OPEN / CLOSE / ABANDON / CHAR / DIRECT and CAS CATALOG work on
files an emulator host keeps, with the documented entry and exit conditions
(the disc versions, as AMSDOS gives them, where they differ: `&1A` ends a text
file read with CAS IN CHAR, and a text file whose length is no whole number of
128-byte records ends as `&1A` too, as its last record would on a disc; a
header made up for a text file has logical length 0; a missing file is
reported as AMSDOS does, "NAME    .EXT not found", with carry false, zero
true and A = `&92`, an error already reported; CAS CATALOG returns carry
false; a file is read and written whole rather than in tape blocks). Headers
hold the name in AMSDOS's form (user 0, the name and type parts padded with
spaces). Files are kept as on an AMSDOS disc: anything but unprotected ASCII
starts with the 128-byte header record (type, data location, logical length,
entry, 24-bit length, checksum), so `.BIN` files from disc images load as they
are.

The host is reached through a request block at `&B580`, the same doorbell
CrispBASIC CPC uses for its files (`rom/cpc/src/os.s` `host_call`, served by
Brickwright between frames): the firmware fills the block, sets the status to
`&FE` and waits about two seconds at most for the host to set it.

| Offset | Field |
|---|---|
| +0 | op: 1 LOAD, 2 SAVE, 3 CAT (as CrispBASIC CPC), 4 READ, 5 WRITE |
| +1 | status: `&FE` pending; 0 done, 1 not found, 2 no room, 3 failed (`&FF`: no host) |
| +2, +3 | the file name, CR-terminated |
| +4, +5 | address |
| +6, +7 | length |
| +8, +9 | result: bytes transferred (set by the host) |
| +10, +11 | offset in the file (READ, WRITE) |
| +12, +13 | the file's size (set by READ) |
| +14 | flags: bit 0 = empty the file before a WRITE |

CAT writes the file names, separated by two spaces and ended by CR, to the
address (at most length bytes). READ copies up to length bytes from offset to
the address; WRITE stores length bytes from the address at offset (a gap reads
as zeros). `test/hostfiles.mjs` is a complete host for tests.

Next: key auto-repeat, more of the jumpblock.

## Build and test

Needs SDCC (`sdasz80`, `sdldz80`, `makebin`) and Python 3.

```sh
./build.sh                       # build/cpc-firmware.rom and build/cpc-ext.rom (16 KiB each)
./test/build-fixtures.sh         # test upper ROMs in build/
BW_CHIPS=/path/to/chips/dist/web node --test test/*.test.mjs
```

The tests boot the ROM on the [floooh/chips](https://github.com/floooh/chips)
CPC 6128 core as built in
[CrispStrobe/chips](https://github.com/CrispStrobe/chips/tree/bw-web)
(`dist/web`), with the extension ROM in slot 7 (`test/fixtures/call-rom.s`
calls KL ROM WALK first, as a BASIC would). No Amstrad ROM is involved.

### Conformance against the original firmware

`test/conformance/` drives every documented entry (main jumpblock, the
indirections and the high kernel jumpblock) with the same inputs on this
firmware and on the original 6128 firmware, in the same emulator, and compares
only what the published interface documents for that entry (listed per entry
in the report). The original ROM is read from a directory the maintainer
provides and is never stored here; only the observed behaviour is recorded.

```sh
CPC_REAL_ROMS=/dir/with/os6128.rom BW_CHIPS=/path/to/chips/dist/web \
  node test/conformance/run.mjs --report   # docs/CONFORMANCE.md, docs/conformance.json
```

Needs a chips build with `bw_dev_state` (CrispStrobe/chips#1 or later). The
generated report holds the current score and every difference.

## Clean-room rules

See [PROVENANCE.md](PROVENANCE.md).
