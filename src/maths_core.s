;; maths_core.s -- the 5-byte real arithmetic: f_add, f_sub, f_mul, f_div,
;; f_cmp, with HL = a (the result goes there), DE = b. Taken from CrispBASIC
;; Compact (compact/src/z80/fp_z80.s, CrispStrobe/crispbasic, BSD-3-Clause,
;; same author, written from the published real format, not from any ROM),
;; with its error exits turned into the maths pack's error flag: an overflow
;; or a division by zero leaves the largest real with the result's sign and
;; sets fp_err. Uses the alternate registers (the firmware owns them, as
;; documented).
;; Real format: bytes 0..3 mantissa LE, bit 7 of byte 3 = sign (implicit 1),
;; byte 4 = exponent + 128 (0 = zero).

;; ------------------------------------------------------------ f_cmp
;; s8 f_cmp(const u8 *a, const u8 *b)  ->  A = -1 / 0 / 1
f_cmp:
        inc     hl
        inc     hl
        inc     hl
        inc     hl                      ; HL = a+4
        inc     de
        inc     de
        inc     de
        inc     de                      ; DE = b+4
        ld      a, (hl)
        or      a
        jr      z, cmp_azero
        ld      a, (de)
        or      a
        jr      z, cmp_sign_a           ; b == 0: sign of a decides
        dec     hl
        dec     de                      ; byte 3
        ld      a, (de)
        xor     (hl)
        jp      m, cmp_sign_a1          ; signs differ
        ld      c, (hl)                 ; C bit 7 = common sign
        inc     hl
        inc     de
        ld      a, (de)
        cp      (hl)                    ; eb - ea
        jr      nz, cmp_mag
        dec     hl
        dec     de
        ld      b, #4
1$:     ld      a, (de)
        cp      (hl)
        jr      nz, cmp_mag
        dec     hl
        dec     de
        djnz    1$
        xor     a
        ret
cmp_mag:                                ; carry set <=> |a| > |b|
        ld      a, #1
        jr      c, 2$
        ld      a, #0xFF
2$:     bit     7, c
        ret     z
        neg
        ret
cmp_sign_a:
        dec     hl
cmp_sign_a1:                            ; HL = a+3
        bit     7, (hl)
        ld      a, #1
        ret     z
        ld      a, #0xFF
        ret
cmp_azero:
        ld      a, (de)
        or      a
        ret     z                       ; both zero
        dec     de
        ld      a, (de)
        rlca                            ; carry = sign of b
        ld      a, #0xFF
        ret     nc                      ; b > 0  -> a < b
        ld      a, #1
        ret

;; ------------------------------------------------------------ f_sub
f_sub:
        push    hl
        ex      de, hl                  ; HL = b
        ld      de, #fx_tmp
        ld      bc, #5
        ldir
        ld      a, (fx_tmp+4)
        or      a
        jr      z, 1$
        ld      a, (fx_tmp+3)
        xor     #0x80
        ld      (fx_tmp+3), a
1$:     pop     hl
        ld      de, #fx_tmp
        ; fall through into f_add

;; ------------------------------------------------------------ f_add
;; void f_add(u8 *a, const u8 *b)   a = a + b
f_add:
        push    hl                      ; (sp) = a
        ld      bc, #4
        ex      de, hl
        add     hl, bc                  ; HL = b+4
        ld      a, (hl)
        or      a
        jr      z, add_ret              ; b == 0
        ex      de, hl                  ; HL = a, DE = b+4
        add     hl, bc                  ; HL = a+4
        ld      a, (hl)
        or      a
        jr      nz, add_both
        ex      de, hl                  ; a == 0: copy b
        ld      c, #5
        lddr
add_ret:
        pop     hl
        ret
add_both:
        ld      a, (de)
        cp      (hl)                    ; eb - ea
        jr      c, 1$
        jr      z, 1$
        ex      de, hl                  ; b has the bigger exponent
1$:     ; HL = big+4, DE = small+4
        ld      a, (hl)
        ld      (fx_exp), a
        ld      a, (de)
        ld      (fx_es), a
        dec     hl
        push    de
        ld      de, #fx_wa+3
        ld      bc, #4
        lddr                            ; wa = big mantissa
        pop     hl                      ; HL = small+4
        ld      a, (fx_wa+3)
        ld      c, a
        and     #0x80
        ld      (fx_sb), a
        ld      a, c
        or      #0x80
        ld      (fx_wa+3), a
        dec     hl
        ld      a, (hl)
        ld      b, a
        and     #0x80
        ld      (fx_ss), a
        set     7, b
        dec     hl
        ld      c, (hl)
        dec     hl
        ld      d, (hl)
        dec     hl
        ld      e, (hl)                 ; BCDE = small mantissa
        ld      a, (fx_es)
        ld      h, a
        ld      a, (fx_exp)
        sub     h                       ; A = alignment shift
        ; the small mantissa shifted right into BCDE and a guard byte L; a
        ; bit shifted out below L sets L's lowest bit (sticky), so the sum
        ; or difference rounds correctly (to nearest, ties to even)
        ld      hl, #0                  ; L = guard, H = sticky
        cp      #41
        jr      c, 2$
        ld      bc, #0                  ; far below: only the sticky bit
        ld      d, b
        ld      e, b
        inc     l
        jr      add_aligned
2$:     or      a
        jr      z, add_aligned
3$:     cp      #8
        jr      c, 4$
        ld      h, l                    ; a whole byte (H: what drops out)
        ld      l, e
        ld      e, d
        ld      d, c
        ld      c, b
        ld      b, #0
        sub     #8
        jr      nz, 3$
        jr      10$
4$:     srl     b
        rr      c
        rr      d
        rr      e
        rr      l
        jr      nc, 11$
        set     0, h
11$:    dec     a
        jr      nz, 4$
10$:    ld      a, h
        or      a
        jr      z, add_aligned
        set     0, l                    ; sticky
add_aligned:
        ld      a, (fx_sb)
        ld      h, a
        ld      a, (fx_ss)
        xor     h
        jr      nz, add_sub
        ; ---- same signs: BCDE.L += wa
        ld      a, (fx_wa)
        add     a, e
        ld      e, a
        ld      a, (fx_wa+1)
        adc     a, d
        ld      d, a
        ld      a, (fx_wa+2)
        adc     a, c
        ld      c, a
        ld      a, (fx_wa+3)
        adc     a, b
        ld      b, a
        jp      nc, add_round
        rr      b
        rr      c
        rr      d
        rr      e
        rr      l
        jr      nc, 5$
        set     0, l                    ; (sticky)
5$:     ld      a, (fx_exp)
        inc     a
        jp      z, mx_ovf
        ld      (fx_exp), a
        jp      add_round
add_sub:
        ; ---- different signs: BCDE.L = wa.0 - BCDE.L
        xor     a
        sub     l
        ld      l, a
        ld      a, (fx_wa)
        sbc     a, e
        ld      e, a
        ld      a, (fx_wa+1)
        sbc     a, d
        ld      d, a
        ld      a, (fx_wa+2)
        sbc     a, c
        ld      c, a
        ld      a, (fx_wa+3)
        sbc     a, b
        ld      b, a
        jr      nc, 6$
        xor     a                       ; (equal exponents: L is 0)
        sub     e
        ld      e, a
        ld      a, #0
        sbc     a, d
        ld      d, a
        ld      a, #0
        sbc     a, c
        ld      c, a
        ld      a, #0
        sbc     a, b
        ld      b, a
        ld      a, (fx_ss)
        ld      (fx_sb), a
6$:     ld      a, b
        or      c
        or      d
        or      e
        or      l
        jp      z, mx_zero
        ld      a, (fx_exp)
        ld      h, a
7$:     ld      a, b
        or      a
        jr      nz, 8$
        ld      b, c
        ld      c, d
        ld      d, e
        ld      e, l
        ld      l, #0
        ld      a, h
        sub     #8
        jp      c, mx_zero
        jp      z, mx_zero
        ld      h, a
        jr      7$
8$:     bit     7, b
        jr      nz, 9$
        sla     l
        rl      e
        rl      d
        rl      c
        rl      b
        dec     h
        jp      z, mx_zero
        jr      8$
9$:     ld      a, h
        ld      (fx_exp), a
add_round:                              ; BCDE normalised, L the bits below
        ld      a, l
        cp      #0x80
        jr      c, add_store            ; below half: as it is
        jr      nz, 12$
        bit     0, e                    ; a tie: to even
        jr      z, add_store
12$:    inc     e
        jr      nz, add_store
        inc     d
        jr      nz, add_store
        inc     c
        jr      nz, add_store
        inc     b
        jr      nz, add_store
        ld      b, #0x80
        ld      a, (fx_exp)
        inc     a
        jp      z, mx_ovf
        ld      (fx_exp), a
add_store:
        pop     hl
        ld      (hl), e
        inc     hl
        ld      (hl), d
        inc     hl
        ld      (hl), c
        inc     hl
        res     7, b
        ld      a, (fx_sb)
        or      b
        ld      (hl), a
        inc     hl
        ld      a, (fx_exp)
        ld      (hl), a
        ret

;; result zero: (sp) = destination
mx_zero:
        pop     hl
        xor     a
        ld      (hl), a
        inc     hl
        ld      (hl), a
        inc     hl
        ld      (hl), a
        inc     hl
        ld      (hl), a
        inc     hl
        ld      (hl), a
        ret

mx_ovf:                                 ; (sp) = destination: the largest
        pop     hl                      ; real with the result's sign, and
        ld      a, #0xFF                ; the error flag
        ld      (hl), a
        inc     hl
        ld      (hl), a
        inc     hl
        ld      (hl), a
        inc     hl
        ld      a, (fx_sb)
        or      #0x7F
        ld      (hl), a
        inc     hl
        ld      (hl), #0xFF
        ld      a, #1
        ld      (fp_err), a
        ret

;; store fx_wa (mantissa), fx_sb (sign), A = exponent; (sp+2) = destination
;; (called with JP, destination is on top of stack)
mx_store_wa:
        pop     hl
        ld      (hl), a                 ; temporarily
        ld      c, a
        ld      de, #fx_wa
        ld      a, (de)
        ld      (hl), a
        inc     hl
        inc     de
        ld      a, (de)
        ld      (hl), a
        inc     hl
        inc     de
        ld      a, (de)
        ld      (hl), a
        inc     hl
        inc     de
        ld      a, (de)
        and     #0x7F
        ld      b, a
        ld      a, (fx_sb)
        or      b
        ld      (hl), a
        inc     hl
        ld      (hl), c
        ret

;; 16-bit exponent in DE (biased) -> A in 1..255, else zero/overflow
;; (destination pointer on top of stack, below our return address)
mx_range:
        ld      a, d
        or      a
        jr      nz, 1$
        ld      a, e
        or      a
        ret     nz
        pop     hl                      ; drop return address
        jr      mx_zero
1$:     pop     hl
        bit     7, d
        jr      nz, mx_zero
        jr      mx_ovf

;; ------------------------------------------------------------ f_mul
;; void f_mul(u8 *a, const u8 *b)   a = a * b
f_mul:
        push    hl
        ld      bc, #4
        add     hl, bc
        ld      a, (hl)
        or      a
        jp      z, mul_ret              ; a == 0
        ex      de, hl                  ; DE = a+4, HL = b
        add     hl, bc                  ; HL = b+4
        ld      a, (hl)
        or      a
        jp      z, mx_zero              ; b == 0
        ld      c, a
        ld      a, (de)
        add     a, c
        ld      c, a
        ld      a, #0
        adc     a, #0
        ld      b, a
        ld      (fx_e16), bc            ; ea + eb
        dec     hl                      ; b+3
        dec     de                      ; a+3
        ld      a, (de)
        xor     (hl)
        and     #0x80
        ld      (fx_sb), a
        ld      a, (hl)
        or      #0x80
        ld      (fx_wb+3), a
        dec     hl
        ld      a, (hl)
        ld      (fx_wb+2), a
        dec     hl
        ld      a, (hl)
        ld      (fx_wb+1), a
        dec     hl
        ld      a, (hl)
        ld      (fx_wb), a
        ex      de, hl                  ; HL = a+3
        ld      a, (hl)
        or      #0x80
        ld      d, a
        dec     hl
        ld      e, (hl)                 ; DE = multiplicand high
        dec     hl
        ld      a, (hl)
        dec     hl
        ld      l, (hl)
        ld      h, a
        push    hl
        exx
        pop     de                      ; DE' = multiplicand low
        ld      hl, #0                  ; HL' = acc low
        ld      b, h                    ; C' = the bits shifted out below
        ld      c, h                    ;   (guard), B' non-zero if any below it
        exx
        ld      hl, #0                  ; HL = acc high
        ; skip low multiplier bytes that are zero (acc stays 0)
        ld      a, (fx_wb)
        or      a
        jr      nz, m0
        ld      a, (fx_wb+1)
        or      a
        jr      nz, m1
        ld      a, (fx_wb+2)
        or      a
        jr      nz, m2
        jr      m3
m0:     call    mulbyte
        ld      a, (fx_wb+1)
m1:     call    mulbyte
        ld      a, (fx_wb+2)
m2:     call    mulbyte
m3:     ld      a, (fx_wb+3)
        call    mulbyte
        ld      de, (fx_e16)
        bit     7, h
        jr      nz, 1$
        exx                             ; normalise: one bit up, the top
        sla     c                       ;   guard bit shifted in
        adc     hl, hl
        exx
        adc     hl, hl
        dec     de
1$:     exx                             ; round to nearest, ties to even
        ld      a, b
        or      a
        jr      z, 3$
        set     0, c                    ; (sticky)
3$:     ld      a, c
        exx
        cp      #0x80
        jr      c, 2$
        jr      nz, 4$
        exx
        bit     0, l
        exx
        jr      z, 2$
4$:     exx
        ld      bc, #1
        add     hl, bc
        exx
        jr      nc, 2$
        inc     hl
        ld      a, h
        or      l
        jr      nz, 2$
        ld      h, #0x80
        inc     de
2$:     ld      (fx_wa+2), hl
        exx
        ld      (fx_wa), hl
        exx
        ld      hl, #-128
        add     hl, de
        ex      de, hl
        call    mx_range
        jp      mx_store_wa
mul_ret:
        pop     hl
        ret

;; acc(HL:HL') = (acc + [mult if bit]) >> 1, for the 8 bits of A (LSB first)
mulbyte:
        ld      b, a
        ld      c, #8
1$:     srl     b
        jr      nc, 2$
        exx
        add     hl, de
        exx
        adc     hl, de
2$:     rr      h
        rr      l
        exx
        rr      h
        rr      l
        rr      c                       ; into the guard byte; what drops
        jr      nc, 3$                  ;   out of it is counted in B'
        inc     b
3$:     exx
        dec     c
        jr      nz, 1$
        ret

;; ------------------------------------------------------------ f_div
;; void f_div(u8 *a, const u8 *b)   a = a / b
f_div:
        push    hl
        ld      bc, #4
        ex      de, hl
        add     hl, bc                  ; HL = b+4
        ld      a, (hl)
        or      a
        jr      nz, 1$
        pop     hl                      ; x / 0: the largest real with
        push    hl                      ;   x's sign, and the error flag
        inc     hl
        inc     hl
        inc     hl
        ld      a, (hl)
        and     #0x80
        ld      (fx_sb), a
        jp      mx_ovf
1$:     ex      de, hl                  ; HL = a, DE = b+4
        add     hl, bc                  ; HL = a+4
        ld      a, (hl)
        or      a
        jp      z, mul_ret              ; 0 / x = 0
        ; e = ea - eb + 128
        ld      c, a
        ld      b, #0
        ld      a, (de)
        push    hl
        ld      l, a
        ld      h, #0
        push    bc
        pop     bc
        ld      a, c
        sub     l
        ld      c, a
        ld      a, b
        sbc     a, h
        ld      b, a                    ; BC = ea - eb
        ld      hl, #128
        add     hl, bc
        ld      (fx_e16), hl
        pop     hl                      ; HL = a+4
        dec     hl
        dec     de                      ; byte 3
        ld      a, (de)
        xor     (hl)
        and     #0x80
        ld      (fx_sb), a
        ; divisor -> DE (high) : DE' (low)
        ex      de, hl                  ; HL = b+3, DE = a+3
        ld      a, (hl)
        or      #0x80
        ld      b, a
        dec     hl
        ld      c, (hl)
        dec     hl
        ld      a, (hl)
        dec     hl
        ld      l, (hl)
        ld      h, a
        push    hl                      ; divisor low
        push    bc                      ; divisor high
        ex      de, hl                  ; HL = a+3
        ld      a, (hl)
        or      #0x80
        ld      b, a
        dec     hl
        ld      c, (hl)
        dec     hl
        ld      a, (hl)
        dec     hl
        ld      l, (hl)
        ld      h, a                    ; HL = remainder low
        push    hl
        exx
        pop     hl                      ; HL' = remainder low
        pop     bc
        pop     de                      ; DE' = divisor low
        push    bc
        ld      bc, #0                  ; BC' = quotient low
        exx
        pop     de                      ; DE = divisor high
        ld      h, b
        ld      l, c                    ; HL = remainder high
        ld      bc, #0                  ; BC = quotient high
        ; r < d ?
        exx
        or      a
        sbc     hl, de
        exx
        sbc     hl, de
        jr      c, 2$
        exx
        add     hl, de                  ; restore (r >= d)
        exx
        adc     hl, de
        push    hl
        ld      hl, (fx_e16)
        inc     hl
        ld      (fx_e16), hl
        pop     hl
        or      a                       ; c = 0
        jr      3$
2$:     exx
        add     hl, de                  ; restore
        exx
        adc     hl, de
        exx
        add     hl, hl                  ; r <<= 1, carry = 33rd bit (1)
        exx
        adc     hl, hl
3$:     ld      a, #32
        ld      (fx_cnt), a
divloop:
        jr      c, 5$
        exx
        or      a
        sbc     hl, de
        exx
        sbc     hl, de
        jr      nc, 6$
        exx
        add     hl, de
        exx
        adc     hl, de
        or      a
        jr      7$
5$:     exx
        or      a
        sbc     hl, de
        exx
        sbc     hl, de
6$:     scf
7$:     exx
        rl      c
        rl      b
        exx
        rl      c
        rl      b
        exx
        add     hl, hl
        exx
        adc     hl, hl
        ld      a, (fx_cnt)
        dec     a
        ld      (fx_cnt), a
        jr      nz, divloop
        ; rounding: next quotient bit
        jr      c, 8$
        exx
        or      a
        sbc     hl, de
        exx
        sbc     hl, de
        jr      c, 9$
8$:     exx
        inc     bc
        ld      a, b
        or      c
        exx
        jr      nz, 9$
        inc     bc
        ld      a, b
        or      c
        jr      nz, 9$
        ld      b, #0x80
        ld      hl, (fx_e16)
        inc     hl
        ld      (fx_e16), hl
9$:     ld      (fx_wa+2), bc
        exx
        ld      (fx_wa), bc
        exx
        ld      de, (fx_e16)
        call    mx_range
        jp      mx_store_wa
