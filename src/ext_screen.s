; ext_screen.s -- the rest of the Screen Pack (extension ROM): SCR FILL BOX,
; SCR FLOOD BOX, SCR UNPACK, SCR REPACK, SCR PIXELS, SCR HORIZONTAL and SCR
; VERTICAL, written on the documented entries (SCR CHAR POSITION, SCR DOT
; POSITION, SCR NEXT LINE, SCR GET MODE, the SCR WRITE indirection), which
; know the screen's base and offset. This ROM sits over the screen at &C000
; while it runs, so screen bytes are read through RAM LAM (RST 4); writes
; always reach RAM.

SCR_GET_MODE    = 0xBC11
SCR_CHAR_POSITION = 0xBC1A
SCR_DOT_POSITION = 0xBC1D
SCR_NEXT_LINE   = 0xBC26
SCR_WRITE_IND   = 0xBDE8
KL_L_ROM_ENABLE = 0xB906
KL_ROM_RESTORE  = 0xB90C
sw_stub         = 0xBE7C        ; 3: a LOW JUMP to the SCR WRITE indirection

; HL = the next byte across, round within its 2 KiB block (keeps AF)
x_inc:
        inc     l
        ret     nz
        inc     h
        push    af
        ld      a, h
        and     #7
        jr      nz, 1$
        ld      a, h
        sub     #8
        ld      h, a
1$:     pop     af
        ret

; SCR PIXELS: B = encoded ink, C = pixel mask, HL = screen byte. AF corrupt.
scr_pixels:
        push    de
        rst     0x20            ; RAM LAM: the screen byte
        ld      e, a
        ld      a, c
        cpl
        and     e
        ld      e, a
        ld      a, b
        and     c
        or      e
        ld      (hl), a
        pop     de
        ret

; SCR FILL BOX: A = encoded ink; H, D = left, right column; L, E = top,
; bottom row (physical). The cells written directly.
scr_fill_box:
        ld      c, a            ; (corners the wrong way round are swapped,
        ld      a, d            ;   so the loops end)
        cp      h
        jr      nc, 51$
        ld      d, h
        ld      h, a
51$:    ld      a, e
        cp      l
        jr      nc, 52$
        ld      e, l
        ld      l, a
52$:    ld      a, c
        push    ix
        ld      ix, #-6
        add     ix, sp
        ld      sp, ix
        ld      0 (ix), a       ; ink, left, right, top, bottom, row
        ld      1 (ix), h
        ld      2 (ix), d
        ld      4 (ix), e
        ld      5 (ix), l
1$:     ld      h, 1 (ix)
        ld      l, 5 (ix)
        call    SCR_CHAR_POSITION       ; HL, B = bytes a character
        ld      a, 2 (ix)
        sub     1 (ix)
        inc     a
        ld      c, a
        xor     a
2$:     add     a, b
        dec     c
        jr      nz, 2$
        ld      c, a            ; bytes across
        ld      b, #8
3$:     push    bc
        push    hl
        ld      b, c
        ld      a, 0 (ix)
4$:     ld      (hl), a
        call    x_inc
        djnz    4$
        pop     hl
        ld      a, h
        add     a, #8
        ld      h, a
        pop     bc
        djnz    3$
        ld      a, 5 (ix)
        cp      4 (ix)
        jr      z, 9$
        inc     5 (ix)
        jr      1$
9$:     ld      hl, #6
        add     hl, sp
        ld      sp, hl
        pop     ix
        ret

; SCR FLOOD BOX: C = encoded ink, HL = top left screen byte, D = bytes
; across, E = screen lines (0 = 256).
scr_flood_box:
1$:     push    hl
        push    de
        ld      b, d
        ld      a, c
2$:     ld      (hl), a
        call    x_inc
        djnz    2$
        pop     de
        pop     hl
        push    bc
        call    SCR_NEXT_LINE
        pop     bc
        dec     e
        jr      nz, 1$
        ret

; SCR UNPACK: HL = a matrix, DE = where its pixel masks go (32, 16 or 8
; bytes in mode 0, 1, 2). The matrix is read with the lower ROM on (the
; firmware's own font lies there), as the firmware itself would read it.
scr_unpack:
        push    ix
        ld      ix, #-8
        add     ix, sp
        ld      sp, ix
        push    de
        call    KL_L_ROM_ENABLE
        push    af
        push    ix
        pop     de
        ld      bc, #8
        ldir                    ; the matrix to the stack
        pop     af
        call    KL_ROM_RESTORE
        call    SCR_GET_MODE
        ld      c, a
        pop     de
        ld      b, #8
1$:     push    bc
        ld      l, 0 (ix)
        inc     ix
        ld      a, c
        or      a
        jr      z, 4$
        dec     a
        jr      z, 3$
        ld      a, l            ; mode 2: as it is
        ld      (de), a
        inc     de
        jr      8$
3$:     ld      b, #2           ; mode 1: two bytes of four pixels
5$:     ld      a, #0x88
        ld      h, #0
6$:     sla     l
        jr      nc, 7$
        ld      c, a
        or      h
        ld      h, a
        ld      a, c
7$:     srl     a
        bit     3, a
        jr      z, 6$           ; (masks &88, &44, &22, &11)
        ld      a, h
        ld      (de), a
        inc     de
        djnz    5$
        jr      8$
4$:     ld      b, #4           ; mode 0: four bytes of two pixels
10$:    xor     a
        sla     l
        jr      nc, 11$
        or      #0xAA
11$:    sla     l
        jr      nc, 12$
        or      #0x55
12$:    ld      (de), a
        inc     de
        djnz    10$
8$:     pop     bc
        djnz    1$
        ld      hl, #8          ; the matrix's room off the stack
        add     hl, sp
        ld      sp, hl
        pop     ix
        ret

; SCR REPACK: A = encoded ink; H = column, L = row (physical); DE = where
; the 8-byte matrix goes: a bit set for each pixel in that ink.
scr_repack:
        push    ix
        push    de
        pop     ix              ; IX = the matrix
        ld      c, a            ; the ink
        push    hl
        call    SCR_GET_MODE
        pop     hl
        ld      d, a            ; D = mode, E = ink
        ld      e, c
        push    de
        call    SCR_CHAR_POSITION       ; HL, B = bytes a character
        pop     de
        ld      c, #8
1$:     push    bc
        push    hl
        ld      0 (ix), #0
2$:     rst     0x20            ; RAM LAM: the screen byte
        xor     e               ; 0 where a pixel is in the ink
        push    bc
        call    rp_bits         ; A = the byte's pixels, B = how many
        ld      c, a
3$:     sla     0 (ix)
        djnz    3$
        ld      a, 0 (ix)
        or      c
        ld      0 (ix), a
        pop     bc
        call    x_inc
        djnz    2$
        inc     ix
        pop     hl
        ld      a, h
        add     a, #8
        ld      h, a
        pop     bc
        dec     c
        jr      nz, 1$
        pop     ix
        ret
; A = a screen byte XOR the ink, D = mode -> A = a bit per pixel (1 where it
; is the ink, the leftmost highest), B = the pixels in a byte
rp_bits:
        push    hl
        ld      h, a
        ld      a, d
        cp      #2
        jr      nz, 1$
        ld      a, h            ; mode 2: each bit
        cpl
        ld      b, #8
        pop     hl
        ret
1$:     ld      l, #0x88        ; mode 1: four pixels
        ld      b, #4
        or      a
        jr      nz, 2$
        ld      l, #0xAA        ; mode 0: two
        ld      b, #2
2$:     push    bc
        ld      c, #0
3$:     ld      a, h
        and     l
        sub     #1              ; carry: the pixel's bits are all 0
        rl      c
        ld      a, d
        or      a
        jr      z, 4$
        srl     l
        jr      5$
4$:     ld      l, #0x55
5$:     djnz    3$
        ld      a, c
        pop     bc
        pop     hl
        ret

; the SCR WRITE indirection as a LOW JUMP in RAM (as it is set now)
sw_make:
        ld      a, #0xCF        ; RST 1
        ld      (sw_stub), a
        ld      hl, (SCR_WRITE_IND + 1)
        set     7, h            ; the upper ROM off, the lower ROM on
        ld      (sw_stub + 1), hl
        ret

; SCR HORIZONTAL: A = encoded ink, DE = first x, BC = last x, HL = y (base
; coordinates). SCR VERTICAL: A = ink, DE = x, HL = first y, BC = last y.
; Each point through the SCR WRITE indirection (the write mode applies).
scr_horizontal:
        push    ix
        ld      ix, #-8
        add     ix, sp
        ld      sp, ix
        ld      1 (ix), #0      ; x moves
        jr      sl_go
scr_vertical:
        push    ix
        ld      ix, #-8
        add     ix, sp
        ld      sp, ix
        ld      1 (ix), #1      ; y moves
sl_go:
        ld      0 (ix), a       ; ink, direction, x, y, last
        ld      2 (ix), e
        ld      3 (ix), d
        ld      4 (ix), l
        ld      5 (ix), h
        ld      6 (ix), c
        ld      7 (ix), b
        call    sw_make
1$:     ld      e, 2 (ix)
        ld      d, 3 (ix)
        ld      l, 4 (ix)
        ld      h, 5 (ix)
        call    SCR_DOT_POSITION        ; HL = byte, C = mask
        ld      b, 0 (ix)
        call    sw_stub         ; SCR WRITE
        ld      a, 1 (ix)
        or      a
        push    ix
        pop     hl
        ld      de, #2          ; HL -> the moving coordinate
        jr      z, 2$
        ld      e, #4
2$:     add     hl, de
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        ld      a, e
        cp      6 (ix)
        jr      nz, 3$
        ld      a, d
        cp      7 (ix)
        jr      z, 9$           ; the last point is drawn
3$:     inc     de
        ld      (hl), d
        dec     hl
        ld      (hl), e
        jr      1$
9$:     ld      hl, #8
        add     hl, sp
        ld      sp, hl
        pop     ix
        ret
