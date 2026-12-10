; Test fixture: a script of firmware calls, written into RAM by the test
; before the first instruction runs (see test/calls.mjs). From &4100, records
; of 9 bytes: address (2), A, C, B, E, D, L, H. Address 0 ends the script;
; address 1 waits A/50 s (A * 6 interrupts). After each call the registers
; are stored from &4800, 8 bytes a record: A, F, C, B, E, D, L, H. &40FF is
; set to &AA at the end; then the ROM idles with interrupts on.
        .module callrom
        .area   _ROM (ABS)
        .org    0xC000
        .db     0, 1, 0, 0
        .dw     0xC000
        jp      start
target  = 0x40F0
sv_ix   = 0x40F2
sv_iy   = 0x40F4
start:
        ld      sp, #0xB000
        ld      de, #0x0040     ; start the background ROMs (the extension
        ld      hl, #0xABFF     ;   ROM in slot 7), as a BASIC does
        call    0xBCCB          ; KL ROM WALK
        ld      ix, #0x4100
        ld      iy, #0x4800
next:
        ld      l, 0(ix)
        ld      h, 1(ix)
        ld      a, h
        or      l
        jr      z, done
        ld      a, h
        or      a
        jr      nz, call1
        ld      a, l
        cp      #1
        jr      nz, call1
        ld      a, 2(ix)        ; wait A/50 s
        or      a
        jr      z, record
w1:     ld      b, #6
w2:     halt
        djnz    w2
        dec     a
        jr      nz, w1
        jr      record
call1:
        ld      (target), hl
        ld      (sv_ix), ix
        ld      (sv_iy), iy
        ld      c, 3(ix)
        ld      b, 4(ix)
        ld      e, 5(ix)
        ld      d, 6(ix)
        ld      l, 7(ix)
        ld      h, 8(ix)
        ld      a, 2(ix)
        call    do_call
        push    af
        ld      ix, (sv_ix)
        ld      iy, (sv_iy)
        ld      2(iy), c
        ld      3(iy), b
        ld      4(iy), e
        ld      5(iy), d
        ld      6(iy), l
        ld      7(iy), h
        pop     de
        ld      0(iy), d
        ld      1(iy), e
record:
        ld      de, #9
        add     ix, de
        ld      de, #8
        add     iy, de
        jr      next
do_call:
        push    hl
        ld      hl, (target)
        ex      (sp), hl
        ret
done:
        ld      a, #0xAA
        ld      (0x40FF), a
idle:
        jr      idle
