# Roadmap

Checkpoint 2026-12-11. The cross-repository handoff is Brickwright's [docs/RETRO-MACHINES.md](https://github.com/CrispStrobe/brickwright/blob/main/docs/RETRO-MACHINES.md).

## State

- **Conformance:** 100% of testable entries against the original 6128 firmware (257 pass, 4 not testable: REAL PREPARE and REAL INTERNAL 1–3, which have no published entry or exit conditions). See [CONFORMANCE.md](CONFORMANCE.md).
- **Memory map:** as on a real 6128. Firmware variables from &B100, high kernel jumpblock at &B900, HIMEM &AB7F (a 6128 without a disc ROM).
- **Extension ROM:** `build/cpc-ext.rom` goes in upper slot 7 and is started by KL ROM WALK. It holds the maths pack, the screen pack and key expansions.
- **Hardware scrolling:** in the lower ROM.
- **Files:** AMSDOS-style, through the host request block at &B580 (ops 1–5). `test/hostfiles.mjs` is the reference host.
- **Tests:** `sh build.sh && sh test/build-fixtures.sh && BW_CHIPS=… node --test test/*.test.mjs` passes 73/73.
- **Consumers:** CrispBASIC CPC and CrispBASIC Compact (crispbasic), and Brickwright (`static/cpc-open`).

## Rules

- **Clean room:** implement from the published firmware manual and black-box behaviour only. Never copy or paraphrase Amstrad ROM code.
- **Real ROMs:** only from a directory outside the repository (`~/.cache/real-roms`), and never committed.
- **Before changing an entry,** rerun the conformance harness: `node test/conformance/run.mjs`, with the real ROMs present.

## Tasks

- [ ] **T-F1: fully correct maths rounding.** sin, cos, exp and log are 86–96% correctly rounded, at most about 1.3 units in the last place. POWER reaches 4.5 units, because it computes exp(y·ln x) without a double-length product. *Done when* every function rounds correctly on 80 random arguments each, or the error is bounded below 1 unit and documented here. Conformance must stay at 100%.
- [ ] **T-F2: ROM budget.** 1467 bytes are free in the lower ROM and 11981 in the extension ROM. *Done when* new features go to the extension ROM by default, and this file and the README carry the current budget after every change.
- [ ] **T-F3: CPC `SOUND` pitch** (shared with crispbasic T-C3). *Done when* the AY period convention is settled from a primary source, and the firmware, CrispBASIC CPC and Compact agree.
