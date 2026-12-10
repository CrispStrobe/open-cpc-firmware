; Test fixture: queue a 0.2 s tone (period 142, about 440 Hz) on channel A at
; full volume, store SOUND QUEUE's carry in &4000, then queue it again at once
; (it waits behind the first: carry set) and store that in &4001.
        .module soundrom
        .area   _ROM (ABS)
        .org    0xC000
        .db     0, 1, 0, 0
        .dw     0xC000
        jp      start
block:
        .db     1, 0, 0         ; channel A, no envelopes
        .dw     142             ; tone period
        .db     0, 15           ; noise period, start volume
        .dw     20              ; 20 x 1/100 s
start:
        ld      sp, #0xC000
        ld      hl, #block
        call    ramq             ; SOUND QUEUE
        ld      a, #0
        rla
        ld      (0x4000), a
        ld      hl, #block
        call    ramq
        ld      a, #0
        rla
        ld      (0x4001), a
wait:
        jr      wait
; SOUND QUEUE's block must lie in the central 32K of RAM (the jumpblock
; turns the upper ROM off): copy it to &8000 first. BC corrupt.
ramq:
        ld      de, #0x8000
        ld      bc, #9
        ldir
        ld      hl, #0x8000
        jp      0xBCAA
