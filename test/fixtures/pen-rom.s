; Test fixture: TXT SET PAPER 1 and TXT CLEAR WINDOW (the whole screen in
; ink 1), then at column 1, row 3 "A" in pen 2 on paper 1 and "B" in pen 3
; on paper 0; then a line feed on the bottom row (scrolls everything up one
; row; the new row is filled with paper 0) and "C" in pen 1 on paper 0.
        .module penrom
        .area   _ROM (ABS)
        .org    0xC000
        .db     0, 1, 0, 0
        .dw     0xC000
        jp      start
start:
        ld      sp, #0xC000
        ld      a, #1
        call    0xBB96          ; TXT SET PAPER
        call    0xBB6C          ; TXT CLEAR WINDOW
        ld      hl, #0x0103     ; column 1, row 3
        call    0xBB75          ; TXT SET CURSOR
        ld      a, #2
        call    0xBB90          ; TXT SET PEN
        ld      a, #'A
        call    0xBB5A          ; TXT OUTPUT
        ld      a, #3
        call    0xBB90
        xor     a
        call    0xBB96
        ld      a, #'B
        call    0xBB5A
        ld      a, #1
        call    0xBB90
        ld      hl, #0x0119     ; column 1, row 25
        call    0xBB75          ; TXT SET CURSOR
        ld      a, #10
        call    0xBB5A          ; line feed: scrolls
        ld      a, #'C
        call    0xBB5A
wait:
        jr      wait
