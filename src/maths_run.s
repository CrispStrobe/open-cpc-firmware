; maths_run.s -- the maths pack's operation interpreter (see maths.s), in
; the room below &0100.
; m_run: the operations inline after the call, three bytes each (op, then
; the destination and the source: 0-8 a work slot M_A..M_I, &80 + n the n-th
; constant from c_one), up to a 0. Ops: 1 copy, 2 add, 3 subtract,
; 4 multiply, 5 divide (dst = dst op src). All registers corrupt.
m_run:
        ex      (sp), hl
1$:     ld      a, (hl)
        or      a
        jr      z, 2$
        inc     hl
        ld      c, a
        ld      a, (hl)
        inc     hl
        call    m_opnd
        push    de              ; the destination
        ld      a, (hl)
        inc     hl
        call    m_opnd          ; DE = the source
        ex      (sp), hl        ; HL = the destination
        ld      a, c
        call    m_op
        pop     hl
        jr      1$
2$:     inc     hl
        ex      (sp), hl
        ret
m_opnd:                         ; A -> DE = its address; HL kept
        push    hl
        ld      hl, #M_A
        bit     7, a
        jr      z, 1$
        ld      hl, #c_one
        and     #0x7F
1$:     ld      e, a
        ld      d, #0
        push    hl
        ld      h, d
        ld      l, e
        add     hl, hl
        add     hl, hl
        add     hl, de          ; 5 x
        ex      de, hl
        pop     hl
        add     hl, de
        ex      de, hl
        pop     hl
        ret
m_op:
        dec     a
        jp      z, mcopy
        dec     a
        jp      z, f_add
        dec     a
        jp      z, f_sub
        dec     a
        jp      z, f_mul
        jp      f_div
