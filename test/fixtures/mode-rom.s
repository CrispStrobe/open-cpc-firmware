; Test fixture: text and graphics in the screen mode given at &4000 (the
; test writes it before boot), with the graphics pen at &4001. Results the
; screen cannot show are stored from &4010 on. With &4002 nonzero it ends by
; setting the mode again (which must reset the window) and printing "Q".
;   1. inks 0..15 set to distinct colours, text pen 3 on paper 0
;   2. "AB" at column 2, row 3; "XY" from the last column of row 5 (X ends
;      the row, Y wraps to row 6); a full row of "Z" on row 8, CR LF, "W"
;      (on row 10: CR first brings the cursor, one past row 8, to row 9)
;   3. control codes: 31,5,7 (move to column 5, row 7), "C", 15,2 (pen 2),
;      "D", 15,3; 1,13 (symbol 13 printed, not obeyed)
;   4. graphics: points at (0,0) and (639,399), a line from (0,100) to
;      (639,100); GRA TEST at (0,0) -> &4010, at (8,8) -> &4011
;   5. window columns 1..3, rows 12..13 (from 0): "abcdefgh" (wraps, scrolls
;      the window once); TXT GET CURSOR -> &4012/&4013 (row, column),
;      TXT GET WINDOW carry -> &4014
;   6. if &4002: SCR SET MODE again, "Q"; TXT GET WINDOW carry -> &4015,
;      TXT GET CURSOR -> &4016/&4017 (row, column)
        .module moderom
        .area   _ROM (ABS)
        .org    0xC000
        .db     0, 1, 0, 0
        .dw     0xC000
        jp      start
inks:
        .db     1, 24, 20, 6, 26, 0, 2, 8, 10, 12, 14, 16, 18, 22, 3, 15
start:
        ld      sp, #0xC000
        ld      a, (0x4000)
        call    0xBC0E          ; SCR SET MODE
        ld      hl, #inks
        xor     a
set_inks:
        ld      b, (hl)
        ld      c, b
        push    af
        push    hl
        call    0xBC32          ; SCR SET INK
        pop     hl
        pop     af
        inc     hl
        inc     a
        cp      #16
        jr      nz, set_inks
        ld      a, #3
        call    0xBB90          ; TXT SET PEN
        ld      hl, #0x0203
        call    0xBB75          ; TXT SET CURSOR
        ld      a, #'A
        call    0xBB5A
        ld      a, #'B
        call    0xBB5A
        ld      a, (0x4000)     ; columns = 20 << mode
        ld      b, a
        ld      a, #20
        inc     b
cols:
        dec     b
        jr      z, have_cols
        add     a, a
        jr      cols
have_cols:
        ld      (0x4020), a
        ld      h, a
        ld      l, #5
        call    0xBB75
        ld      a, #'X
        call    0xBB5A
        ld      a, #'Y
        call    0xBB5A
        ld      hl, #0x0108
        call    0xBB75
        ld      a, (0x4020)
        ld      b, a
zs:
        ld      a, #'Z
        call    0xBB5A
        djnz    zs
        ld      a, #13
        call    0xBB5A
        ld      a, #10
        call    0xBB5A
        ld      a, #'W
        call    0xBB5A
        ld      hl, #codes
codes_loop:
        ld      a, (hl)
        cp      #0xFF
        jr      z, graphics
        call    0xBB5A
        inc     hl
        jr      codes_loop
codes:
        .db     31, 5, 7, 'C, 15, 2, 'D, 15, 3, 1, 13, 0xFF
graphics:
        ld      a, (0x4001)
        call    0xBBDE          ; GRA SET PEN
        ld      de, #0
        ld      hl, #0
        call    0xBBEA          ; GRA PLOT ABSOLUTE
        ld      de, #639
        ld      hl, #399
        call    0xBBEA
        ld      de, #0
        ld      hl, #100
        call    0xBBC0          ; GRA MOVE ABSOLUTE
        ld      de, #639
        ld      hl, #100
        call    0xBBF6          ; GRA LINE ABSOLUTE
        ld      de, #0
        ld      hl, #0
        call    0xBBF0          ; GRA TEST ABSOLUTE
        ld      (0x4010), a
        ld      de, #8
        ld      hl, #8
        call    0xBBF0
        ld      (0x4011), a
        ld      h, #1           ; window: columns 1..3, rows 12..13
        ld      d, #3
        ld      l, #12
        ld      e, #13
        call    0xBB66          ; TXT WIN ENABLE
        ld      hl, #letters
window_loop:
        ld      a, (hl)
        or      a
        jr      z, window_done
        call    0xBB5A
        inc     hl
        jr      window_loop
letters:
        .ascii  "abcdefgh"
        .db     0
window_done:
        call    0xBB78          ; TXT GET CURSOR
        ld      (0x4012), hl
        call    0xBB69          ; TXT GET WINDOW
        ld      a, #0
        rla
        ld      (0x4014), a
        ld      a, (0x4002)
        or      a
        jr      z, wait
        ld      a, (0x4000)
        call    0xBC0E
        ld      a, #'Q
        call    0xBB5A
        call    0xBB69
        ld      a, #0
        rla
        ld      (0x4015), a
        call    0xBB78
        ld      (0x4016), hl
wait:
        jr      wait
