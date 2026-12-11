; maths.s -- the 664/6128 maths table (&BD61-&BDBE), included by firmware.s.
;
; Reals are 5 bytes: 4 mantissa bytes, least significant first, the sign in
; bit 7 of the fourth (the mantissa's leading 1 is implied), then the
; exponent + 128 (0: the real is zero). The entries take the real at HL (and
; a second one at DE), leave the result at HL and return carry true, or carry
; false after an overflow, a division by zero or an argument out of range.
; Written from that interface and black-box observation of its results; the
; arithmetic core is maths_core.s; the functions reduce their argument and
; sum short Taylor series with constants from tools/gen_tables.py.

; RAM (in the firmware's area, see firmware.s)
fx_wa           = 0xB510        ; 4: arithmetic core work area
fx_exp          = 0xB514
fx_es           = 0xB515
fx_sb           = 0xB516
fx_ss           = 0xB517
fx_e16          = 0xB518        ; 2
fx_cnt          = 0xB51A
fx_wb           = 0xB51B        ; 4
fx_tmp          = 0xB51F        ; 5
fp_err          = 0xB524        ; 1 after an error
ang_mode        = 0xB525        ; SET ANGLE MODE: 0 radians, else degrees
m_mode          = 0xB526        ; m_toint: 0 truncate, 1 round, 2 round down
m_isg           = 0xB527        ; a sign (0 or &80)
m_cnt           = 0xB528
m_k             = 0xB529        ; 2: a small integer
m_q             = 0xB52B        ; quadrant, flags
m_frac          = 0xB52C        ; m_toint: non-zero if bits were dropped
m_ptr           = 0xB52D        ; 2
m_hx            = 0xB50E        ; 2: m_horner's x
M_A             = 0xB530        ; real work slots, 5 bytes each
M_B             = 0xB535
M_C             = 0xB53A
M_D             = 0xB53F
M_E             = 0xB544
M_F             = 0xB549
M_G             = 0xB54E
M_H             = 0xB553
M_I             = 0xB558        ; .. &B55C


        .include "src/maths_core.s"


; (HL) = (DE), 5 bytes; BC, DE, HL kept.
mcopy:
        push    bc
        push    de
        push    hl
        ex      de, hl
        ld      bc, #5
        ldir
        pop     hl
        pop     de
        pop     bc
        ret

m_err:
        ld      a, #1
        ld      (fp_err), a
        ret

; carry true unless an error was flagged
m_done:
        ld      a, (fp_err)
        or      a
        scf
        ret     z
        xor     a
        ret

m_pcbc:
        push    bc
        ret

; ---- entries on two operands ----------------------------------------------
; REAL ADD, REAL MULT, REAL DIV: (HL) = (HL) op (DE). HL, DE kept.
real_add:
        ld      bc, #f_add
        jr      m_binop
real_mult:
        ld      bc, #f_mul
        jr      m_binop
real_div:
        ld      bc, #f_div
m_binop:
        push    hl
        push    de
        xor     a
        ld      (fp_err), a
        call    m_pcbc
        pop     de
        pop     hl
        jr      m_done

; REAL REVERSE SUB: (HL) = (DE) - (HL).
real_reverse_sub:
        push    hl
        push    de
        xor     a
        ld      (fp_err), a
        push    hl
        ld      hl, #M_A        ; M_A = (DE)
        call    mcopy
        pop     de
        push    de
        call    f_sub           ; M_A = (DE) - (HL)
        pop     hl
        ld      de, #M_A
        call    mcopy
        pop     de
        pop     hl
        jr      m_done

; REAL COMPARE: A = 1, 0 or -1 as (HL) is above, equal to or below (DE).
real_compare:
        push    bc
        push    de
        push    hl
        call    f_cmp
        pop     hl
        pop     de
        pop     bc
        ret

; ---- conversions -----------------------------------------------------------
; BCDE (B most significant) with sign A (bit 7) as a real at HL. HL kept.
m_fromu32:
        push    hl
        and     #0x80
        ld      (m_isg), a
        ld      l, #128 + 32
        ld      a, b
        or      c
        or      d
        or      e
        jr      z, 3$
1$:     ld      a, b            ; whole bytes first
        or      a
        jr      nz, 2$
        ld      b, c
        ld      c, d
        ld      d, e
        ld      e, a
        ld      a, l
        sub     #8
        ld      l, a
        jr      1$
2$:     bit     7, b
        jr      nz, 4$
        sla     e
        rl      d
        rl      c
        rl      b
        dec     l
        jr      2$
3$:     ld      l, #0           ; zero
        ld      bc, #0
4$:     ld      a, l
        pop     hl
        push    hl
        ld      (hl), e
        inc     hl
        ld      (hl), d
        inc     hl
        ld      (hl), c
        inc     hl
        res     7, b
        push    af
        ld      a, (m_isg)
        or      b
        ld      (hl), a
        pop     af
        inc     hl
        ld      (hl), a
        pop     hl
        ret

; DE as a signed 16-bit integer, as a real at HL. HL kept.
m_froms16:
        ld      bc, #0
        ld      a, d
        or      a
        jp      p, m_fromu32
        xor     a               ; negate DE
        sub     e
        ld      e, a
        sbc     a, a
        sub     d
        ld      d, a
        ld      a, #0x80
        jr      m_fromu32

; The real at HL as a 32-bit magnitude in BCDE, A = its sign (bit 7), carry
; false if it does not fit; C on entry = 0 truncate, 1 round (halves away
; from zero), 2 round down. m_frac non-zero if fraction bits were dropped.
; HL kept.
m_toint:
        push    hl
        ld      a, c
        ld      (m_mode), a
        inc     hl
        inc     hl
        inc     hl
        ld      a, (hl)
        and     #0x80
        ld      (m_isg), a
        inc     hl
        ld      a, (hl)         ; exponent
        ld      bc, #0
        ld      d, b
        ld      e, b
        ld      (m_frac), a     ; (0 if the real is zero)
        or      a
        jr      z, ti_done
        sub     #128
        jr      z, ti_small     ; 0.5 <= |x| < 1
        jr      c, ti_small
        cp      #33
        jr      nc, ti_ovf
        dec     hl
        ld      b, (hl)
        set     7, b
        dec     hl
        ld      c, (hl)
        dec     hl
        ld      d, (hl)
        dec     hl
        ld      e, (hl)
        neg
        add     a, #32          ; right shifts
        ld      (m_cnt), a
        ld      hl, #0          ; H: dropped bits before the last, L: the last
        or      a
        jr      z, 2$
1$:     ld      a, l
        or      h
        ld      h, a
        srl     b
        rr      c
        rr      d
        rr      e
        ld      a, #0
        rla
        ld      l, a
        ld      a, (m_cnt)
        dec     a
        ld      (m_cnt), a
        jr      nz, 1$
2$:     ld      a, h
        or      l
        ld      (m_frac), a
        ld      a, (m_mode)
        dec     a
        jr      z, 3$
        dec     a
        jr      nz, ti_done     ; truncate
        ld      a, (m_isg)      ; round down: a negative with a fraction
        or      a               ;   goes one further from zero
        jr      z, ti_done
        ld      a, h
        or      l
        jr      z, ti_done
        jr      ti_inc
3$:     ld      a, l            ; round: the first dropped bit
        or      a
        jr      z, ti_done
ti_inc: inc     e
        jr      nz, ti_done
        inc     d
        jr      nz, ti_done
        inc     c
        jr      nz, ti_done
        inc     b
        jr      z, ti_ovf
ti_done:
        pop     hl
        ld      a, (m_isg)
        scf
        ret
ti_ovf: pop     hl
        ld      a, (m_isg)
        or      a
        ret
ti_small:                       ; |x| < 1: A = 0 if 0.5 <= |x|
        ld      a, #1
        ld      (m_frac), a
        ld      a, (m_mode)
        dec     a
        jr      nz, 4$
        ld      a, (hl)         ; round: 1 if the exponent is &80
        cp      #128
        jr      nz, ti_done
        jr      ti_inc
4$:     dec     a
        jr      nz, ti_done     ; truncate: 0
        ld      a, (m_isg)
        or      a
        jr      z, ti_done
        jr      ti_inc          ; round down a negative: 1 (magnitude)

; INTEGER TO REAL: HL = magnitude, A bit 7 = sign; the real goes to DE.
; Exit: HL = DE, carry true.
real_integer_to_real:
        push    de
        ex      de, hl
        ld      bc, #0
        call    m_fromu32
        pop     hl
        scf
        ret

; BINARY TO REAL: the 4-byte magnitude at HL, A bit 7 = sign, as a real in
; place. HL kept, carry true.
real_binary_to_real:
        push    hl
        push    af
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        inc     hl
        ld      c, (hl)
        inc     hl
        ld      b, (hl)
        pop     af
        pop     hl
        call    m_fromu32
        scf
        ret

; REAL TO INTEGER: HL = the real at HL rounded, as a magnitude (A bit 7 =
; its sign); carry false if it is 65536 or more.
real_to_integer:
        push    bc
        push    de
        ld      c, #1
        call    m_toint
        jr      nc, 1$
        ld      (m_cnt), a      ; the sign
        ld      a, b
        or      c
        jr      nz, 1$
        ld      a, (m_cnt)
        ex      de, hl          ; HL = the integer
        pop     de
        pop     bc
        scf
        ret
1$:     pop     de
        pop     bc
        or      a
        ret

; REAL TO BINARY (rounded), REAL FIX (truncated), REAL INT (rounded down):
; the magnitude as 4 bytes at HL (the fifth is left), B = the sign;
; carry false if it does not fit in 32 bits.
real_to_binary:
        ld      c, #1
        jr      m_tobin
real_fix:
        ld      c, #0
        jr      m_tobin
real_int:
        ld      c, #2
m_tobin:
        push    de
        call    m_toint
        push    af
        jr      nc, 1$
        push    hl
        ld      (hl), e
        inc     hl
        ld      (hl), d
        inc     hl
        ld      (hl), c
        inc     hl
        ld      (hl), b
        pop     hl
1$:     pop     af
        ld      b, a
        pop     de
        ret

; ---- entries on one operand: (HL) = f((HL)), HL and DE kept ---------------
m_unary:                        ; BC = the routine, on M_A
        push    de
        push    hl
        xor     a
        ld      (fp_err), a
        ex      de, hl
        ld      hl, #M_A
        call    mcopy
        call    m_pcbc
        pop     hl
        push    hl
        ld      de, #M_A
        call    mcopy
        pop     hl
        pop     de
        jp      m_done

real_sqr:
        ld      bc, #m_sqr
        jr      m_unary
real_log:
        ld      bc, #m_log
        jr      m_unary
real_log10:
        ld      bc, #m_log10
        jr      m_unary
real_exp:
        ld      bc, #m_exp
        jr      m_unary
real_sin:
        ld      bc, #m_sin
        jr      m_unary
real_cos:
        ld      bc, #m_cos
        jr      m_unary
real_tan:
        ld      bc, #m_tan
        jr      m_unary
real_arctan:
        ld      bc, #m_atn
        jr      m_unary

; REAL POWER: (HL) = (HL) ^ (DE).
real_power:
        push    hl
        push    de
        ld      hl, #M_I
        call    mcopy           ; M_I = the exponent
        pop     de
        pop     hl
        ld      bc, #m_pow
        jr      m_unary

; REAL TIMES 10 A: (HL) = (HL) * 10^A, A signed.
real_times_10_a:
        ld      (m_k), a
        ld      bc, #m_times10
        jr      m_unary

; SET ANGLE MODE: A = 0 radians, else degrees.
set_angle_mode:
        ld      (ang_mode), a
        ret

; ---- the functions, on M_A -------------------------------------------------
m_times10:
        ld      a, (m_k)
        or      a
        ret     z
        jp      p, 1$
        neg
1$:     ld      (m_q), a        ; |A|
        call    m_run
        .db     1, 2, 0x80 + (c_one - c_one) / 5
        .db     0
        ld      hl, #c_pow10    ; 10^(bits 0-4 of |A|) in M_C
        ld      b, #5
2$:     push    bc
        push    hl
        ld      a, (m_q)
        rrca
        ld      (m_q), a
        jr      nc, 3$
        ex      de, hl
        ld      hl, #M_C
        call    f_mul
3$:     pop     hl
        ld      de, #5
        add     hl, de
        pop     bc
        djnz    2$
        call    m_scale         ; M_A times or divided by M_C
        ld      a, (m_q)        ; |A| >> 5: 10^32 once or more
        and     #0x07
        ret     z
        ld      b, a
4$:     push    bc
        call    m_run
        .db     1, 2, 0x80 + (c_pow10+25 - c_one) / 5
        .db     0
        call    m_scale
        pop     bc
        djnz    4$
        ret
m_scale:
        ld      hl, #M_A
        ld      de, #M_C
        ld      a, (m_k)
        or      a
        jp      p, f_mul
        jp      f_div

; SQR: correctly rounded. With x = m 2^(e-32) (m the 32-bit mantissa), the
; root's mantissa is the integer square root of N = m 2^32 (e even) or m 2^31
; (e odd), worked out a bit at a time with its remainder; rounded up if the
; remainder exceeds the root (then N lies above (root + 1/2)^2).
SQ_N    = M_B                   ; 8: N, shifted out at the top into SQ_REM
SQ_REM  = M_B + 8               ; 5: the remainder
SQ_ROOT = M_E                   ; 4: the root
SQ_T    = M_F                   ; 5: 4 root + 1
m_sqr:
        ld      a, (M_A + 4)
        or      a
        ret     z
        ld      a, (M_A + 3)
        or      a
        jp      m, m_err
        ld      hl, #SQ_N       ; N, the remainder, the root: 0
        ld      b, #SQ_ROOT + 4 - SQ_N
1$:     ld      (hl), #0
        inc     hl
        djnz    1$
        ld      hl, #M_A        ; N's top half: the mantissa
        ld      de, #SQ_N + 4
        ld      bc, #4
        ldir
        ld      hl, #SQ_N + 7
        set     7, (hl)
        ld      a, (M_A + 4)    ; the root's exponent: (E + odd) / 2 + 64
        bit     0, a
        jr      z, 2$
        ld      b, #8           ; e odd: N / 2
        or      a
3$:     rr      (hl)
        dec     hl
        djnz    3$
        add     a, #1
2$:     rra
        add     a, #64
        ld      (M_A + 4), a
        ld      b, #32
4$:     push    bc
        call    sq_shl          ; two more bits of N into the remainder
        call    sq_shl
        ld      hl, #SQ_ROOT    ; T = 4 root + 1
        ld      de, #SQ_T
        ld      bc, #4
        ldir
        xor     a
        ld      (de), a
        call    sq_t2
        call    sq_t2
        ld      hl, #SQ_T
        set     0, (hl)
        ld      hl, #SQ_REM     ; remainder - T
        ld      de, #SQ_T
        ld      b, #5
        or      a
5$:     ld      a, (de)
        ld      c, a
        ld      a, (hl)
        sbc     a, c
        ld      (hl), a
        inc     hl
        inc     de
        djnz    5$
        jr      nc, 7$          ; it fits: a 1 in the root
        ld      hl, #SQ_REM     ; it does not: put it back, a 0
        ld      de, #SQ_T
        ld      b, #5
        or      a
6$:     ld      a, (de)
        adc     a, (hl)
        ld      (hl), a
        inc     hl
        inc     de
        djnz    6$
        or      a
        jr      8$
7$:     scf
8$:     ld      hl, #SQ_ROOT
        ld      b, #4
9$:     rl      (hl)
        inc     hl
        djnz    9$
        pop     bc
        djnz    4$
        ld      hl, #SQ_REM     ; remainder - root - 1: no borrow, round up
        ld      de, #SQ_ROOT
        ld      b, #4
        scf
10$:    ld      a, (de)
        ld      c, a
        ld      a, (hl)
        sbc     a, c
        inc     hl
        inc     de
        djnz    10$
        ld      a, (hl)
        sbc     a, #0
        jr      c, 12$
        ld      hl, #SQ_ROOT
        ld      b, #4
11$:    inc     (hl)
        jr      nz, 12$
        inc     hl
        djnz    11$
        ld      hl, #SQ_ROOT + 3        ; 2^32: 2^31, one more in the exponent
        ld      (hl), #0x80
        ld      hl, #M_A + 4
        inc     (hl)
12$:    ld      hl, #SQ_ROOT
        ld      de, #M_A
        ld      bc, #4
        ldir
        ld      hl, #M_A + 3
        res     7, (hl)
        ret
sq_shl:                         ; N and the remainder (13 bytes) one bit up
        ld      hl, #SQ_N
        ld      b, #13
        or      a
1$:     rl      (hl)
        inc     hl
        djnz    1$
        ret
sq_t2:                          ; T one bit up
        ld      hl, #SQ_T
        ld      b, #5
        or      a
1$:     rl      (hl)
        inc     hl
        djnz    1$
        ret

; M_A minus the nearest multiple k of a constant: HL -> 3 reals (1/c, c's
; high part, the rest). A = k AND 3, m_k = k.
m_reduce:
        ld      (m_ptr), hl
        call    m_run
        .db     1, 4, 0
        .db     0
        ld      hl, #M_E
        ld      de, (m_ptr)
        call    f_mul
        ld      hl, #M_E
        ld      c, #1
        call    m_toint         ; k, rounded
        ld      h, a            ; (the sign)
        ld      a, h
        or      a
        jr      z, 1$
        xor     a               ; negate DE
        sub     e
        ld      e, a
        sbc     a, a
        sub     d
        ld      d, a
1$:     ld      (m_k), de
        ld      hl, #M_E
        call    m_froms16
        ld      b, #2
2$:     push    bc
        ld      hl, (m_ptr)
        ld      de, #5
        add     hl, de
        ld      (m_ptr), hl
        call    m_run
        .db     1, 5, 4
        .db     0
        ld      hl, #M_F
        ld      de, (m_ptr)
        call    f_mul
        call    m_run
        .db     3, 0, 5
        .db     0
        pop     bc
        djnz    2$
        ld      a, (m_k)
        and     #3
        ret

; M_C = polynomial in the real at DE with B coefficients from HL (highest
; first): c0, then M_C * x + ci.
m_horner:
        ld      (m_ptr), hl
        ld      (m_hx), de
        push    bc
        ex      de, hl
        ld      hl, #M_C
        call    mcopy
        pop     bc
        dec     b
1$:     push    bc
        ld      hl, #M_C
        ld      de, (m_hx)
        call    f_mul
        ld      hl, (m_ptr)
        ld      de, #5
        add     hl, de
        ld      (m_ptr), hl
        ex      de, hl
        ld      hl, #M_C
        call    f_add
        pop     bc
        djnz    1$
        ret

m_to_radians:
        ld      a, (ang_mode)
        or      a
        ret     z
        call    m_run
        .db     4, 0, 0x80 + (c_pi180 - c_one) / 5
        .db     0
        ret

m_sin:
        call    m_to_radians
        xor     a
        jr      m_sincos
m_cos:
        call    m_to_radians
        ld      a, #1
m_sincos:                       ; A = 1 for the cosine
        push    af
        ld      a, (M_A + 4)
        cp      #128 + 16       ; |x| >= 32768: out of range
        jr      c, 1$
        pop     af
        jp      m_err
1$:     ld      hl, #c_trigred
        call    m_reduce
        pop     bc
        add     a, b
        and     #3
        ld      (m_q), a
        call    m_run
        .db     1, 1, 0
        .db     4, 1, 0  ; r^2
        .db     0
        ld      a, (m_q)
        rrca
        jr      nc, 2$
        ld      hl, #c_cos      ; cos r = 1 + r^2 (-1/2! + r^2 (...))
        ld      de, #M_B
        ld      b, #6
        call    m_horner
        call    m_run
        .db     4, 2, 1
        .db     2, 2, 0x80 + (c_one - c_one) / 5
        .db     0
        jr      3$
2$:     ld      hl, #c_sin      ; sin r = r + r r^2 (-1/3! + ...)
        ld      de, #M_B
        ld      b, #5
        call    m_horner
        call    m_run
        .db     4, 2, 1
        .db     4, 2, 0
        .db     2, 2, 0
        .db     0
3$:     ld      a, (m_q)
        and     #2
        jr      z, 4$
        ld      a, (M_C + 4)
        or      a
        jr      z, 4$
        ld      a, (M_C + 3)
        xor     #0x80
        ld      (M_C + 3), a
4$:
        call    m_run
        .db     1, 0, 2
        .db     0
        ret

m_tan:
        call    m_run
        .db     1, 6, 0
        .db     0
        call    m_sin
        call    m_run
        .db     1, 7, 0
        .db     1, 0, 6
        .db     0
        call    m_cos
        call    m_run
        .db     1, 1, 0
        .db     1, 0, 7
        .db     5, 0, 1
        .db     0
        ret

; EXP: x = k ln 2 + r, e^x = 2^k e^r.
m_exp:
        ld      a, (M_A + 4)
        cp      #128 + 8        ; |x| >= 128
        jr      c, 1$
        ld      a, (M_A + 3)
        or      a
        jp      p, m_ovf
        xor     a               ; a large negative: 0
        ld      (M_A + 4), a
        ret
1$:     ld      hl, #c_expred
        call    m_reduce
        ld      hl, #c_exp
        ld      de, #M_A
        ld      b, #9
        call    m_horner        ; 1/10! .. 1/2!
        call    m_run
        .db     4, 2, 0
        .db     2, 2, 0x80 + (c_one - c_one) / 5
        .db     4, 2, 0
        .db     2, 2, 0x80 + (c_one - c_one) / 5
        .db     0
        ld      hl, (m_k)       ; the exponent plus k
        ld      a, (M_C + 4)
        ld      e, a
        ld      d, #0
        add     hl, de
        ld      a, h
        or      a
        jp      m, 2$           ; below zero: 0
        jr      nz, m_ovf
        ld      a, l
        or      a
        jr      z, 2$
        ld      (M_C + 4), a
        call    m_run
        .db     1, 0, 2
        .db     0
        ret
2$:     xor     a
        ld      (M_A + 4), a
        ret
m_ovf:                          ; the largest real, positive
        ld      hl, #M_A
        ld      a, #0xFF
        ld      (hl), a
        inc     hl
        ld      (hl), a
        inc     hl
        ld      (hl), a
        inc     hl
        ld      (hl), #0x7F
        inc     hl
        ld      (hl), a
        jp      m_err

; LOG: x = m 2^e with m in [sqrt(1/2), sqrt 2); ln m = 2 atanh z, z =
; (m - 1) / (m + 1); ln x = ln m + e ln 2.
m_log:
        call    m_logs
        ret     nz
        call    m_run           ; + k ln 2: its short high part (exact in
        .db     1, 4, 3         ;   the product) after the rest
        .db     4, 3, 0x80 + (c_expred + 10 - c_one) / 5
        .db     2, 2, 3
        .db     4, 4, 0x80 + (c_expred + 5 - c_one) / 5
        .db     2, 2, 4
        .db     1, 0, 2
        .db     0
        ret
; M_C = ln m (the series), M_D = e; NZ after an error
m_logs:
        ld      a, (M_A + 4)
        or      a
        jr      z, 9$
        ld      a, (M_A + 3)
        or      a
        jp      p, 8$
9$:     call    m_err           ; (A = 1: NZ)
        or      a
        ret
8$:
        ld      a, (M_A + 4)
        sub     #128
        ld      e, a
        sbc     a, a
        ld      d, a
        ld      (m_k), de       ; e
        ld      a, #128
        ld      (M_A + 4), a
        ld      hl, #M_A
        ld      de, #c_sqrt_half
        call    f_cmp
        or      a
        jp      p, 1$
        ld      hl, #M_A + 4
        inc     (hl)
        ld      hl, (m_k)
        dec     hl
        ld      (m_k), hl
1$:
        call    m_run
        .db     1, 1, 0
        .db     3, 1, 0x80 + (c_one - c_one) / 5
        .db     1, 3, 0
        .db     2, 3, 0x80 + (c_one - c_one) / 5
        .db     5, 1, 3  ; z
        .db     1, 3, 1
        .db     4, 3, 1  ; z^2
        .db     0
        ld      hl, #c_log
        ld      de, #M_D
        ld      b, #6
        call    m_horner        ; 2/13 .. 2/3
        call    m_run
        .db     4, 2, 3
        .db     2, 2, 0x80 + (c_one - c_one) / 5
        .db     2, 2, 0x80 + (c_one - c_one) / 5
        .db     4, 2, 1
        .db     0
        ld      de, (m_k)
        ld      hl, #M_D
        call    m_froms16
        xor     a               ; Z: no error
        ret

; LOG10: ln m log10 e + e log10 2, log10 2 in two parts as ln 2 above.
m_log10:
        call    m_logs
        ret     nz
        call    m_run
        .db     4, 2, 0x80 + (c_log10e - c_one) / 5
        .db     1, 4, 3
        .db     4, 3, 0x80 + (c_lg2red + 5 - c_one) / 5
        .db     2, 2, 3
        .db     4, 4, 0x80 + (c_lg2red - c_one) / 5
        .db     2, 2, 4
        .db     1, 0, 2
        .db     0
        ret

; POWER: M_A ^ M_I. A whole exponent below 32768 by repeated squaring,
; otherwise exp(y ln x).
m_pow:
        ld      hl, #M_I
        ld      c, #0
        call    m_toint
        jr      nc, 3$
        ld      (m_q), a        ; the exponent's sign
        ld      a, (m_frac)
        or      a
        jr      nz, 3$
        ld      a, b
        or      c
        jr      nz, 3$
        bit     7, d
        jr      nz, 3$
        ld      (m_k), de       ; n
        call    m_run
        .db     1, 2, 0x80 + (c_one - c_one) / 5
        .db     1, 3, 0
        .db     0
1$:     ld      hl, (m_k)
        ld      a, h
        or      l
        jr      z, 2$
        srl     h
        rr      l
        ld      (m_k), hl
        jr      nc, 4$
        call    m_run
        .db     4, 2, 3
        .db     0
4$:     ld      hl, (m_k)
        ld      a, h
        or      l
        jr      z, 2$
        call    m_run
        .db     4, 3, 3
        .db     0
        jr      1$
2$:     ld      a, (m_q)
        or      a
        jr      z, 5$
        call    m_run
        .db     1, 3, 0x80 + (c_one - c_one) / 5
        .db     5, 3, 2
        .db     1, 2, 3
        .db     0
5$:
        call    m_run
        .db     1, 0, 2
        .db     0
        ret
3$:     ld      a, (M_A + 4)    ; 0 ^ y = 0
        or      a
        ret     z
        call    m_log           ; (a negative x: error)
        call    m_run
        .db     4, 0, 8
        .db     0
        jp      m_exp

; ARCTAN: |x| > 1 -> pi/2 - atn(1/|x|); two halvings atn x = 2 atn(x / (1 +
; sqr(1 + x^2))) bring it below tan(pi/16); then the odd series to x^13.
m_atn:
        ld      a, (M_A + 3)
        and     #0x80
        ld      (m_isg), a
        push    af
        ld      a, (M_A + 3)
        and     #0x7F
        ld      (M_A + 3), a
        xor     a
        ld      (m_q), a
        ld      hl, #M_A
        ld      de, #c_one
        call    f_cmp
        dec     a
        jr      nz, 1$
        call    m_run
        .db     1, 1, 0x80 + (c_one - c_one) / 5
        .db     5, 1, 0
        .db     1, 0, 1
        .db     0
        ld      a, #1
        ld      (m_q), a
1$:     ld      b, #2
2$:     push    bc
        call    m_run
        .db     1, 7, 0
        .db     4, 0, 7
        .db     2, 0, 0x80 + (c_one - c_one) / 5
        .db     0
        call    m_sqr
        call    m_run
        .db     2, 0, 0x80 + (c_one - c_one) / 5
        .db     1, 6, 0
        .db     1, 0, 7
        .db     5, 0, 6
        .db     0
        pop     bc
        djnz    2$
        call    m_run
        .db     1, 4, 0  ; the sum
        .db     1, 5, 0
        .db     4, 5, 0  ; x^2
        .db     1, 6, 0  ; the power
        .db     0
        ld      a, #3
3$:     push    af
        call    m_run
        .db     4, 6, 5
        .db     0
        ld      a, (M_G + 3)
        xor     #0x80
        ld      (M_G + 3), a
        call    m_run
        .db     1, 7, 6
        .db     0
        pop     af
        push    af
        ld      e, a
        ld      d, #0
        ld      hl, #M_D
        call    m_froms16
        call    m_run
        .db     5, 7, 3
        .db     2, 4, 7
        .db     0
        pop     af
        add     a, #2
        cp      #15
        jr      c, 3$
        ld      a, (M_E + 4)    ; times 4
        or      a
        jr      z, 4$
        add     a, #2
        ld      (M_E + 4), a
4$:     ld      a, (m_q)
        or      a
        jr      z, 5$
        call    m_run
        .db     1, 1, 0x80 + (c_trigred+5 - c_one) / 5
        .db     3, 1, 4
        .db     2, 1, 0x80 + (c_trigred+10 - c_one) / 5
        .db     1, 4, 1
        .db     0
5$:     pop     af              ; the sign
        or      a
        jr      z, 6$
        ld      a, (M_E + 4)
        or      a
        jr      z, 6$
        ld      a, (M_E + 3)
        or      #0x80
        ld      (M_E + 3), a
6$:
        call    m_run
        .db     1, 0, 4
        .db     0
        ld      a, (ang_mode)
        or      a
        ret     z
        call    m_run
        .db     4, 0, 0x80 + (c_180pi - c_one) / 5
        .db     0
        ret

        .include "build/mconsts.inc"
