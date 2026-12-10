; ext_real.s -- REAL MOVE, RND, RND0, NEG, SGN, PI (moved from firmware.s)
; ---- maths (reals: 4 mantissa bytes, least significant first, the top bit
; of the fourth replaced by the sign; then the exponent, &80 + n for
; 0.1mmm.. x 2^n; exponent 0 is zero) -------------------------------------------
; REAL MOVE: copy the real at DE to HL. Carry set.
real_move:
        push    bc
        push    de
        push    hl
        ex      de, hl
        ld      bc, #5
        ldir
        pop     hl
        pop     de
        pop     bc
        scf
        ret
; REAL RND: HL = where to put a random real, 0 <= x < 1. A = its top mantissa
; byte (a random byte), carry set; HL kept. The generator is a 32-bit
; xorshift (shifts 13, 17, 5).
real_rnd:
        push    bc
        push    de
        push    hl
        call    rnd_step
        ld      hl, (rnd_seed)
        ld      de, (rnd_seed + 2)
        ld      c, #0x80
        ld      a, d
        or      e
        or      h
        or      l
        jr      nz, 1$
        ld      c, a            ; zero
        jr      3$
1$:     bit     7, d            ; normalise: top bit set, exponent down
        jr      nz, 2$
        add     hl, hl
        rl      e
        rl      d
        dec     c
        jr      1$
2$:     res     7, d            ; positive
3$:     ld      (rnd_last), hl
        ld      (rnd_last + 2), de
        ld      a, c
        ld      (rnd_last + 4), a
        pop     hl
        push    hl
        jr      rnd_out
; REAL RND(0): HL = where to put the last random real again.
real_rnd0:
        push    bc
        push    de
        push    hl
rnd_out:
        ex      de, hl
        ld      hl, #rnd_last
        ld      bc, #5
        ldir
        pop     hl
        pop     de
        pop     bc
        ld      a, (rnd_last + 3)
        scf
        ret
rnd_step:
        ld      a, (rnd_seed + 2)       ; x ^= x << 13
        ld      d, a
        ld      a, (rnd_seed + 1)
        ld      e, a
        ld      a, (rnd_seed)
        ld      h, a
        ld      l, #0
        call    shl32_5
        call    xor_seed
        ld      hl, (rnd_seed + 2)      ; x ^= x >> 17
        srl     h
        rr      l
        ld      de, #0
        call    xor_seed
        ld      hl, (rnd_seed)          ; x ^= x << 5
        ld      de, (rnd_seed + 2)
        call    shl32_5
; XOR DEHL (D most significant) into the generator state.
xor_seed:
        ld      a, (rnd_seed)
        xor     l
        ld      (rnd_seed), a
        ld      a, (rnd_seed + 1)
        xor     h
        ld      (rnd_seed + 1), a
        ld      a, (rnd_seed + 2)
        xor     e
        ld      (rnd_seed + 2), a
        ld      a, (rnd_seed + 3)
        xor     d
        ld      (rnd_seed + 3), a
        ret
shl32_5:
        ld      b, #5
1$:     add     hl, hl
        rl      e
        rl      d
        djnz    1$
        ret
; REAL UNARY MINUS: negate the real at HL (zero stays zero). A = its fourth
; byte.
real_neg:
        push    hl
        inc     hl
        inc     hl
        inc     hl
        inc     hl
        ld      a, (hl)
        dec     hl
        or      a
        ld      a, (hl)
        jr      z, 1$
        xor     #0x80
        ld      (hl), a
1$:     pop     hl
        or      a
        ret
; REAL SIGNUM: A = 1, 0 or -1 for the real at HL.
real_sgn:
        push    hl
        inc     hl
        inc     hl
        inc     hl
        inc     hl
        ld      a, (hl)
        or      a
        jr      z, 2$
        dec     hl
        ld      a, (hl)
        rla
        ld      a, #1
        jr      nc, 2$
        ld      a, #0xFF
2$:     pop     hl
        ret
; REAL PI: HL = where to put pi.
real_pi:
        push    bc
        push    de
        push    hl
        ex      de, hl
        ld      hl, #pi_real
        ld      bc, #5
        ldir
        pop     hl
        pop     de
        pop     bc
        scf
        ret
pi_real:        .db     0xA2, 0xDA, 0x0F, 0x49, 0x82

