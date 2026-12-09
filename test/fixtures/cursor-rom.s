; Test fixture: the cursor blob and ESC.
;   "A" at the top left, then TXT CUR ON: the blob shows on column 2, row 1.
;   When the test sets &4001: "C" is printed (the blob moves on to column 3).
;   When the test sets &4002: TXT CUR OFF, then "D".
;   Meanwhile every character KM READ CHAR returns is stored at &4000 (ESC
;   reads as &FC).
        .module cursorrom
        .area   _ROM (ABS)
        .org    0xC000
        .db     0, 1, 0, 0
        .dw     0xC000
        jp      start
start:
        ld      sp, #0xC000
        ld      a, #'A
        call    0xBB5A          ; TXT OUTPUT
        call    0xBB81          ; TXT CUR ON
step1:
        call    keys
        ld      a, (0x4001)
        or      a
        jr      z, step1
        ld      a, #'C
        call    0xBB5A
step2:
        call    keys
        ld      a, (0x4002)
        or      a
        jr      z, step2
        call    0xBB84          ; TXT CUR OFF
        ld      a, #'D
        call    0xBB5A
wait:
        call    keys
        jr      wait
keys:
        call    0xBB09          ; KM READ CHAR
        ret     nc
        ld      (0x4000), a
        ret
