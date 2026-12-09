; Test fixture: sets the cursor, reads it back with TXT GET CURSOR into
; &4001/&4002, then keeps writing KM TEST KEY for ESC (key 66) to &4000.
        .module testkeyrom
        .area   _ROM (ABS)
        .org    0xC000
        .db     0, 1, 0, 0
        .dw     0xC000
        jp      start
start:
        ld      sp, #0xC000
        ld      h, #4
        ld      l, #3
        call    0xBB75          ; TXT SET CURSOR
        ld      hl, #0
        call    0xBB78          ; TXT GET CURSOR
        ld      a, h
        ld      (0x4001), a
        ld      a, l
        ld      (0x4002), a
loop:
        ld      a, #66          ; ESC
        call    0xBB1E          ; KM TEST KEY
        ld      a, #0
        jr      z, store
        inc     a
store:
        ld      (0x4000), a
        jr      loop
