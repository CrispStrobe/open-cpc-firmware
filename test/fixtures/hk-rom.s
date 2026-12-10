; Test fixture: the high and low kernel jumpblocks. The checks run from RAM
; (&8000, copied there first), since they switch the upper ROM. Results go
; to &4000 + n (see test/kernel.test.mjs); &40FF = &AA at the end. The test
; puts &5A in RAM at &3FFF and a second ROM (class 1, mark 5, version 6) in
; upper slot 1. Header of this ROM: class 0, mark 7, version 9.
        .module hkrom
        .area   _ROM (ABS)
        .org    0xC000
        .db     0, 7, 9, 0
        .dw     0xC000
        jp      start
RES     = 0x4000
RAM     = 0x8000
start:
        ld      hl, #ramcode
        ld      de, #RAM
        ld      bc, #ramend - ramcode
        ldir
        ld      hl, #sub3000    ; a routine for RAM under the lower ROM
        ld      de, #0x3000
        ld      bc, #sub3000_end - sub3000
        ldir
        jp      RAM
sub3000:
        ld      a, (0x3FFF)
        ret
sub3000_end:

; everything below runs at RAM + (label - ramcode)
ramcode:
        ld      a, (0x3FFF)
        ld      (RES + 0), a      ; lower ROM off on entry: the RAM marker
        call    0xB906          ; KL L ROM ENABLE
        ld      (RES + 1), a      ;   previous state
        ld      a, (0x3FFF)
        ld      (RES + 2), a      ;   the ROM's byte
        ld      a, (RES + 1)
        call    0xB90C          ; KL ROM RESTORE
        ld      a, (0x3FFF)
        ld      (RES + 3), a      ;   the marker again
        call    0xB909          ; KL L ROM DISABLE (already off)
        ld      (RES + 4), a
        call    0xB903          ; KL U ROM DISABLE
        ld      (RES + 5), a
        ld      a, (0xC006)
        ld      (RES + 6), a      ;   screen RAM
        call    0xB900          ; KL U ROM ENABLE
        ld      (RES + 7), a
        ld      a, (0xC006)
        ld      (RES + 8), a      ;   the JP of this ROM
        call    0xB912          ; KL CURR SELECTION
        ld      (RES + 9), a
        ld      c, #0
        call    0xB915          ; KL PROBE ROM 0
        ld      (RES + 10), a
        ld      (RES + 11), hl
        ld      a, c
        ld      (RES + 13), a     ;   C kept
        ld      c, #1
        call    0xB915          ; KL PROBE ROM 1
        ld      (RES + 14), a
        ld      (RES + 15), hl
        ld      c, #1
        call    0xB90F          ; KL ROM SELECT 1
        ld      (RES + 17), bc    ;   C = previous ROM, B = previous state
        ld      a, (0xC001)
        ld      (RES + 19), a     ;   ROM 1's mark
        call    0xB912
        ld      (RES + 20), a
        call    0xB918          ; KL ROM DESELECT
        ld      a, c
        ld      (RES + 21), a     ;   the ROM that was selected
        ld      a, (0xC001)
        ld      (RES + 22), a     ;   ROM 0's mark again
        ; KL LDIR: 6 bytes, registers as LDIR leaves them, A kept
        ld      hl, #0x5D00
        ld      b, #6
        ld      a, #1
1$:     ld      (hl), a
        inc     hl
        inc     a
        djnz    1$
        ld      hl, #0x5D00
        ld      de, #0x5E00
        ld      bc, #6
        ld      a, #0x42
        call    0xB91B
        ld      (RES + 23), hl
        ld      (RES + 25), de
        ld      (RES + 27), bc
        ld      (RES + 37), a
        ld      a, #0x77        ; RAM under this ROM, read with the ROMs off
        ld      (0xC006), a
        call    0xB906          ; (and with the lower ROM on)
        push    af
        ld      hl, #0xC006
        ld      de, #RES + 29
        ld      bc, #1
        call    0xB91B
        ld      hl, #0x3FFF
        ld      de, #RES + 30
        ld      bc, #1
        call    0xB91B
        pop     af
        call    0xB90C
        ld      hl, #0x5D05     ; KL LDDR
        ld      de, #0x5E15
        ld      bc, #6
        call    0xB91E
        ld      (RES + 31), hl
        ld      (RES + 33), de
        ld      (RES + 35), bc
        call    0xB921          ; KL POLL SYNCHRONOUS
        ld      a, #0
        rla
        ld      (RES + 38), a
        di
        call    0xB92A          ; KL SCAN NEEDED
        ld      a, (0xB155)     ;   the firmware's scan divider
        ld      (RES + 39), a
        ei
        ; a main jumpblock entry with the lower ROM off: LOW JUMP turns it on
        ; and back off, and the upper ROM back on
        call    0xBC11          ; SCR GET MODE
        ld      (RES + 40), a
        ld      a, (0x3FFF)
        ld      (RES + 41), a
        ld      a, (0xC006)
        ld      (RES + 42), a
        ; KL LOW PCHL and RST 1 to RAM under the lower ROM (L bit set), with
        ; the lower ROM on before
        call    0xB906
        push    af
        ld      hl, #0x7000
        call    0x000B
        ld      (RES + 43), a
        call    lj - ramcode + RAM
        ld      (RES + 44), a
        pop     af
        call    0xB90C
        ; the interrupt runs with the lower ROM off: time goes on
        call    0xBD0D          ; KL TIME PLEASE
        ld      (RES + 48), hl
        ld      b, #12
2$:     halt
        djnz    2$
        call    0xBD0D
        ld      (RES + 50), hl
        ; RST 4 RAM LAM with the lower ROM on
        call    0xB906
        push    af
        ld      hl, #0x3FFF
        rst     0x20
        ld      (RES + 46), a
        pop     af
        call    0xB90C
        ; PCBC and PCHL
        ld      bc, #ret33 - ramcode + RAM
        call    0x000E
        ld      (RES + 47), a
        ld      hl, #ret44 - ramcode + RAM
        call    0x001E
        ld      (RES + 52), a
        ld      a, #0xAA
        ld      (RES + 0xFF), a
idle:
        jr      idle
lj:
        rst     0x08
        .dw     0x7000
ret33:
        ld      a, #0x33
        ret
ret44:
        ld      a, #0x44
        ret
ramend:
