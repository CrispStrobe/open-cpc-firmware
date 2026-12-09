; Test fixture: a foreground upper ROM that uses only documented jumpblock
; entries. Prints a line, draws a diagonal across the screen, stores the
; time in RAM at &4000 and waits.
        .module hellorom
        .area   _ROM (ABS)
        .org    0xC000
        .db     0, 1, 0, 0      ; type 0 (foreground), mark, version, modification
        .dw     names
        jp      start
names:
        .ascii  "HELL"
        .db     0x80 + 'O'
        .db     0
start:
        ld      sp, #0xC000
        ld      a, #1
        call    0xBC0E          ; SCR SET MODE: clears with this ROM switched in
        ld      hl, #message
print:
        ld      a, (hl)
        or      a
        jr      z, draw
        call    0xBB5A          ; TXT OUTPUT
        inc     hl
        jr      print
draw:
        ld      a, #1
        call    0xBBDE          ; GRA SET PEN
        ld      de, #0
        ld      hl, #0
        call    0xBBC0          ; GRA MOVE ABSOLUTE
        ld      de, #639
        ld      hl, #399
        call    0xBBF6          ; GRA LINE ABSOLUTE
        call    0xBD0D          ; KL TIME PLEASE
        ld      (0x4000), hl
        ld      (0x4002), de
wait:
        jr      wait
message:
        .ascii  "Hello from ROM 0"
        .db     13, 0
