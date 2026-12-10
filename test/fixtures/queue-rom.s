; Test fixture: the sound queue with envelopes and noise. The test logs every
; sound chip register write (a breakpoint on the firmware's psg_write).
;   - amplitude envelope 1: 3 steps of -5, 2/100 s each; tone envelope 1:
;     2 steps of +50, 3/100 s each. Carries -> &4007, &4008; SOUND A ADDRESS 1
;     -> &400A (HL)
;   - on channel A: a held tone (period 100, volume 15, 0.1 s), a sound on
;     amplitude envelope 1 with duration 0 (period 150, volume 15), a tone
;     on tone envelope 1 (period 200, volume 12, 0.1 s), noise only (noise
;     period 20, tone period 0, volume 9, 0.05 s), then a fifth sound, which
;     the full queue refuses. Carries -> &4000..&4004
;   - SOUND CHECK A while all wait behind the held one -> &4005
;   - SOUND RELEASE A; wait until A is idle with an empty queue
;   - channels B and C together (period 300, 1 s); after 0.05 s a flushing
;     sound on C (period 400, 0.05 s); 0.03 s later SOUND CHECK B -> &400C,
;     SOUND CHECK C -> &400D; then &400F = 1 (done)
        .module queuerom
        .area   _ROM (ABS)
        .org    0xC000
        .db     0, 1, 0, 0
        .dw     0xC000
        jp      start
aenv:   .db     1, 3, 0xFB, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
tenv:   .db     1, 2, 50, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
; channels, ampl env, tone env, period, noise, volume, duration
s_held: .db     0x41, 0, 0
        .dw     100
        .db     0, 15
        .dw     10
s_aenv: .db     1, 1, 0
        .dw     150
        .db     0, 15
        .dw     0
s_tenv: .db     1, 0, 1
        .dw     200
        .db     0, 12
        .dw     10
s_noise: .db    1, 0, 0
        .dw     0
        .db     20, 9
        .dw     5
s_bc:   .db     6, 0, 0
        .dw     300
        .db     0, 10
        .dw     100
s_flush: .db    0x84, 0, 0
        .dw     400
        .db     0, 11
        .dw     5
start:
        ld      sp, #0xC000
        ld      a, #1
        ld      hl, #aenv
        call    0xBCBC          ; SOUND AMPL ENVELOPE
        call    carry
        ld      (0x4007), a
        ld      a, #1
        ld      hl, #tenv
        call    0xBCBF          ; SOUND TONE ENVELOPE
        call    carry
        ld      (0x4008), a
        ld      a, #1
        call    0xBCC2          ; SOUND A ADDRESS
        ld      (0x400A), hl
        ld      ix, #0x4000
        ld      hl, #s_held
        call    queue
        ld      hl, #s_aenv
        call    queue
        ld      hl, #s_tenv
        call    queue
        ld      hl, #s_noise
        call    queue
        ld      hl, #s_held     ; fifth: refused
        call    queue
        ld      a, #1
        call    0xBCAD          ; SOUND CHECK
        ld      (0x4005), a
        ld      b, #30          ; 0.1 s: nothing may start while held
        call    pause
        ld      a, #1
        call    0xBCB3          ; SOUND RELEASE
idle:
        halt
        ld      a, #1
        call    0xBCAD
        cp      #QFREE
        jr      nz, idle
        ld      hl, #s_bc
        call    ramq
        ld      b, #15
        call    pause
        ld      hl, #s_flush
        call    ramq
        ld      b, #9
        call    pause
        ld      a, #2
        call    0xBCAD
        ld      (0x400C), a
        ld      a, #4
        call    0xBCAD
        ld      (0x400D), a
        ld      a, #1
        ld      (0x400F), a
wait:
        jr      wait
QFREE = 4
queue:                          ; SOUND QUEUE (HL), carry -> (IX), IX + 1
        call    ramq
        call    carry
        ld      0(ix), a
        inc     ix
        ret
carry:
        ld      a, #0
        rla
        ret
pause:                          ; B / 300 s
        halt
        djnz    pause
        ret
; SOUND QUEUE's block must lie in the central 32K of RAM (the jumpblock
; turns the upper ROM off): copy it to &8000 first. BC corrupt.
ramq:
        ld      de, #0x8000
        ld      bc, #9
        ldir
        ld      hl, #0x8000
        jp      0xBCAA
