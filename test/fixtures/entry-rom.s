; Test fixture: how a foreground ROM is entered. At &C006 it stores SP, BC,
; DE, HL (&4000..&4007), the byte read at &3FFF (&4008: RAM there means the
; lower ROM is off) and at &C006 (&4009: &C3 means this ROM is on), then has
; the firmware print, draw and change mode so that its RAM is busy, and sets
; &40FF = &AA.
        .module entryrom
        .area   _ROM (ABS)
        .org    0xC000
        .db     0, 1, 0, 0
        .dw     0xC000
        jp      start
start:
        ld      (0x4000), sp
        ld      (0x4002), bc
        ld      (0x4004), de
        ld      (0x4006), hl
        ld      a, (0x3FFF)
        ld      (0x4008), a
        ld      a, (0xC006)
        ld      (0x4009), a
        ld      a, #2
        call    0xBC0E          ; SCR SET MODE
        ld      b, #0
1$:     ld      a, b
        and     #0x3F
        add     a, #0x30
        call    0xBB5A          ; TXT OUTPUT
        djnz    1$
        ld      de, #0
        ld      hl, #0
        call    0xBBC0          ; GRA MOVE ABSOLUTE
        ld      de, #639
        ld      hl, #399
        call    0xBBF6          ; GRA LINE ABSOLUTE
        ld      b, #20
2$:     halt
        djnz    2$
        ld      a, #1
        call    0xBC0E
        ld      a, #0xAA
        ld      (0x40FF), a
idle:
        jr      idle
