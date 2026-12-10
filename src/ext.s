; SPDX-License-Identifier: BSD-3-Clause
; Open CPC firmware extension ROM: a background ROM for upper ROM slot 7 (where
; a 6128 has AMSDOS), written under the same rules as the lower ROM (see
; PROVENANCE.md). The lower ROM's 16 KiB are full; this ROM holds the 664/6128
; maths table and the rest of the jumpblock that is not needed to start the
; machine. A foreground program starts it with KL ROM WALK (or KL INIT BACK
; 7), as it starts AMSDOS on a 6128: its initialisation entry then points
; each of its jumpblock entries at itself, as AMSDOS does for the cassette
; entries: RST 3 (FAR CALL) with the address of a three-byte far address
; (routine, this ROM's select) in RAM at EXT_FAR. It takes no memory from the
; pool. Its routines run with this ROM on and the lower ROM off, so they
; reach the firmware only through the jumpblock.
;
;   sh build.sh   ->  build/cpc-ext.rom (16 KiB, for upper ROM slot 7)

        .module cpcext
        .area   _ROM (ABS)

EXT_FAR         = 0xBE80        ; the far addresses, 3 bytes per entry
rnd_seed        = 0xB4F0        ; (firmware RAM, set at boot) REAL RND state
rnd_last        = 0xB4F4
KL_CURR_SELECTION = 0xB912

        .org    0xC000
        .db     1               ; a background ROM
        .db     1, 0, 0         ; mark 1, version 0, modification 0
        .dw     ext_names
        jp      ext_init        ; &C006: the initialisation entry
ext_names:
        .ascii  "OPEN CPC EX"   ; (a space: no BASIC command reaches it)
        .db     'T' + 0x80
        .db     0

; DE, HL = the memory pool (kept: no memory is taken). Carry true.
ext_init:
        push    de
        push    hl
        push    ix
        call    exp_init        ; (keeps the jumpblock's key entries first)
        call    KL_CURR_SELECTION       ; A = this ROM's select
        ld      c, a
        ld      ix, #ext_table
        ld      hl, #EXT_FAR
        ld      b, #EXT_N
1$:     ld      e, 0 (ix)       ; DE = the jumpblock entry
        ld      d, 1 (ix)
        ld      a, #0xDF        ; RST 3, far address at HL
        ld      (de), a
        inc     de
        ld      a, l
        ld      (de), a
        inc     de
        ld      a, h
        ld      (de), a
        ld      a, 2 (ix)       ; the far address: routine, ROM
        ld      (hl), a
        inc     hl
        ld      a, 3 (ix)
        ld      (hl), a
        inc     hl
        ld      (hl), c
        inc     hl
        ld      de, #4
        add     ix, de
        djnz    1$
        pop     ix
        pop     hl
        pop     de
        scf
        ret

        .include "build/extjb.inc"
        .include "src/ext_real.s"
        .include "src/maths.s"
        .include "src/maths_run.s"
        .include "src/ext_keys.s"
        .include "src/ext_screen.s"
