; ext_keys.s -- expansion tokens (extension ROM): KM SET EXPAND, KM GET
; EXPAND and KM EXP BUFFER (SOFT 968 section 3.7). The lower ROM's KM READ
; CHAR / KM WAIT CHAR pass an expansion's characters out one at a time
; (src/expand.s), so that reading keys stays a LOW JUMP: a FAR CALL would
; put back the upper ROM selection the firmware knows of, not one a program
; made by writing the ROM select port itself.
;
; The buffer holds the 32 strings in token order, each as its length and its
; characters. The default buffer is at EXP_DEF (122 bytes, in the area this
; ROM uses, 107 bytes); the defaults (Appendix IV) take 49 bytes.

exp_buf         = 0xBE00        ; 2: the buffer
exp_size        = 0xBE02        ; 2: its length
exp_tok         = 0xBE04        ; the token being expanded (0: none)
exp_pos         = 0xBE05        ; the next character of it
exp_new         = 0xBE0C        ; KM SET EXPAND: the new length
exp_old         = 0xBE0D        ; 2: the old string
exp_src         = 0xBE0F        ; 2: the rest of the buffer
EXP_DEF         = 0xBE11        ; the default buffer, to &BE7F
EXP_DEF_SIZE    = 0xBE7C - EXP_DEF   ; (then ext_screen's sw_stub)

; at initialisation: the default buffer
exp_init:
        ld      de, #EXP_DEF
        ld      hl, #EXP_DEF_SIZE
        ; on into km_exp_buffer

; KM EXP BUFFER: DE = buffer, HL = its length (49 or more). Carry true.
km_exp_buffer:
        push    de
        ld      de, #49
        or      a
        sbc     hl, de
        add     hl, de
        pop     de
        ccf
        ret     nc              ; too short: carry false
        ld      (exp_buf), de
        ld      (exp_size), hl
        xor     a
        ld      (exp_tok), a
        ld      hl, #exp_defaults
        ld      bc, #exp_defaults_end - exp_defaults
        ldir
        scf
        ret
exp_defaults:                   ; Appendix IV: tokens 0-12, then 19 empty
        .db     1, '0', 1, '1', 1, '2', 1, '3', 1, '4'
        .db     1, '5', 1, '6', 1, '7', 1, '8', 1, '9'
        .db     1, '.', 1, 13, 5, 'R', 'U', 'N', '"', 13
        .db     0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
exp_defaults_end:

; A = a token (&80-&9F, or 0-31) -> HL = its length byte in the buffer, B =
; that length; carry false if A is not a token
exp_find:
        and     #0x7F
        cp      #32
        ret     nc
        ld      c, a
        ld      hl, (exp_buf)
        inc     c
1$:     dec     c
        ld      b, (hl)
        scf
        ret     z
        ld      a, b
        inc     a
        add     a, l
        ld      l, a
        jr      nc, 1$
        inc     h
        jr      1$

; HL -> the byte after the last string in the buffer
exp_end:
        ld      a, #31
        call    exp_find
        ld      a, b
        inc     a
        add     a, l
        ld      l, a
        ret     nc
        inc     h
        ret

; KM GET EXPAND: A = token, L = character number -> A, carry true.
km_get_expand:
        push    bc
        push    hl
        ld      e, l
        call    exp_find
        jr      nc, 9$
        ld      a, e
        cp      b
        jr      nc, 8$          ; past the end
        inc     a
        add     a, l
        ld      l, a
        jr      nc, 1$
        inc     h
1$:     ld      a, (hl)
        scf
        jr      9$
8$:     or      a
9$:     pop     hl
        pop     bc
        ret

; KM SET EXPAND: B = token, C = length, HL = string. Carry true if it fits.
km_set_expand:
        push    hl              ; the string
        ld      a, c
        ld      (exp_new), a
        ld      a, b
        call    exp_find        ; HL = the old string, B = its length
        jr      nc, 9$
        ld      (exp_old), hl
        ld      a, (exp_new)    ; DE = the growth (signed)
        sub     b
        ld      e, a
        sbc     a, a
        ld      d, a
        push    de
        call    exp_end
        ld      de, (exp_buf)
        or      a
        sbc     hl, de          ; the bytes in use
        pop     de
        push    de
        add     hl, de
        ex      de, hl
        ld      hl, (exp_size)
        or      a
        sbc     hl, de          ; room left after the change
        pop     de
        jr      c, 9$
        xor     a
        ld      (exp_tok), a    ; (an expansion being read is cut short)
        ld      hl, (exp_old)   ; the rest of the buffer, after the old string
        ld      c, (hl)
        ld      b, #0
        inc     bc
        add     hl, bc
        ld      (exp_src), hl
        push    de
        call    exp_end
        pop     de
        ld      bc, (exp_src)
        or      a
        sbc     hl, bc          ; its length
        jr      z, 4$
        ld      b, h
        ld      c, l
        ld      hl, (exp_src)
        bit     7, d
        jr      nz, 2$
        add     hl, bc          ; growing: from its end down
        dec     hl
        push    hl
        add     hl, de
        ex      de, hl
        pop     hl
        lddr
        jr      4$
2$:     push    hl              ; shrinking: from its start up
        add     hl, de
        ex      de, hl
        pop     hl
        ldir
4$:     ld      hl, (exp_old)   ; the new string
        ld      a, (exp_new)
        ld      (hl), a
        inc     hl
        ex      de, hl
        pop     hl
        or      a
        jr      z, 5$
        ld      c, a
        ld      b, #0
        ldir
5$:     scf
        ret
9$:     pop     hl
        or      a
        ret

