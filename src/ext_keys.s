; ext_keys.s -- expansion tokens (extension ROM): KM SET EXPAND, KM GET
; EXPAND, KM EXP BUFFER, and KM READ CHAR / KM WAIT CHAR that pass the
; characters of an expansion string out one at a time (SOFT 968 section 3.7).
; The lower ROM's KM READ CHAR / WAIT CHAR (or whatever the jumpblock held
; when this ROM started) are kept in RAM and called for the keys themselves.
;
; The buffer holds the 32 strings in token order, each as its length and its
; characters. The default buffer is at EXP_DEF (122 bytes, in the area this
; ROM uses, 111 bytes); the defaults (Appendix IV) take 49 bytes.

exp_buf         = 0xBE00        ; 2: the buffer
exp_size        = 0xBE02        ; 2: its length
exp_tok         = 0xBE04        ; the token being expanded (0: none)
exp_pos         = 0xBE05        ; the next character of it
orig_read       = 0xBE06        ; 3: the jumpblock's KM READ CHAR before ours
orig_wait       = 0xBE09        ; 3: and KM WAIT CHAR
exp_new         = 0xBE0C        ; KM SET EXPAND: the new length
exp_old         = 0xBE0D        ; 2: the old string
exp_src         = 0xBE0F        ; 2: the rest of the buffer
EXP_DEF         = 0xBE11        ; the default buffer, to &BE7F
EXP_DEF_SIZE    = 0xBE80 - EXP_DEF
KM_WAIT_CHAR    = 0xBB06
KM_READ_CHAR    = 0xBB09

; at initialisation, before the jumpblock is patched: keep the old entries,
; set the default buffer
exp_init:
        ld      hl, #KM_WAIT_CHAR
        ld      de, #orig_wait
        ld      bc, #3
        ldir
        ld      hl, #KM_READ_CHAR
        ld      de, #orig_read
        ld      c, #3
        ldir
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

; the next character of the expansion being read: carry and A, or carry
; false when there is none (or it has ended)
exp_next:
        ld      a, (exp_tok)
        or      a
        ret     z
        push    bc
        push    de
        push    hl
        call    exp_find
        ld      a, (exp_pos)
        cp      b
        jr      nc, 1$
        inc     a
        ld      (exp_pos), a
        add     a, l
        ld      l, a
        jr      nc, 2$
        inc     h
2$:     ld      a, (hl)
        scf
        jr      3$
1$:     xor     a               ; ended
        ld      (exp_tok), a
3$:     pop     hl
        pop     de
        pop     bc
        ret

; A = a key's character: an expansion token starts its string (carry and the
; first character; an empty string: carry false, read the next key)
exp_start:
        cp      #0x80
        jr      c, 1$           ; a character
        cp      #0xA0
        jr      c, 2$
1$:     scf
        ret
2$:     ld      (exp_tok), a
        xor     a
        ld      (exp_pos), a
        jr      exp_next

; KM READ CHAR: carry and A = a character from an expansion or the keys.
km_read_char_x:
        call    exp_next
        ret     c
        call    orig_read
        ret     nc
        call    exp_start
        ret     c
        jr      km_read_char_x
; KM WAIT CHAR: the same, waiting for a key.
km_wait_char_x:
        call    exp_next
        ret     c
        call    orig_wait
        call    exp_start
        ret     c
        jr      km_wait_char_x
