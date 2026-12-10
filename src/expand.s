; expand.s -- KM READ CHAR / KM WAIT CHAR with expansion tokens: a key that
; gives a token (&80-&9F) gives its string, a character at a time, when the
; extension ROM has set up the expansion buffer (src/ext_keys.s; the buffer:
; the 32 strings in token order, each its length and its characters). A
; character KM CHAR RETURN put back is passed on as it is.

exp_buf         = 0xBE00        ; 2: the buffer (0: none, no expansions)
exp_tok         = 0xBE04        ; the token being expanded (0: none)
exp_pos         = 0xBE05        ; the next character of it

; A = a token -> HL = its length byte, B = its length
xp_find:
        and     #0x1F
        ld      c, a
        ld      hl, (exp_buf)
        inc     c
1$:     dec     c
        ld      b, (hl)
        ret     z
        ld      a, b
        inc     a
        add     a, l
        ld      l, a
        jr      nc, 1$
        inc     h
        jr      1$

; carry and A = the expansion's next character; carry false if none
xp_next:
        ld      a, (exp_tok)
        or      a
        ret     z
        push    bc
        push    hl
        call    xp_find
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
        pop     bc
        ret

; KM READ CHAR: carry and A = a character from an expansion or the keys
km_read_char_x:
        call    xp_next
        ret     c
        ld      a, (kret)       ; put back by KM CHAR RETURN: as it is
        or      a
        jp      nz, km_read_char
        call    km_read_char
        ret     nc
        cp      #0x80
        jr      c, 1$
        cp      #0xA0
        jr      nc, 1$
        push    hl              ; a token: its string, if there is a buffer
        ld      hl, (exp_buf)
        ld      h, a            ; (keep the token)
        ld      a, (exp_buf + 1)
        or      l
        ld      a, h
        pop     hl
        jr      z, 1$
        ld      (exp_tok), a
        xor     a
        ld      (exp_pos), a
        jr      km_read_char_x  ; its first character, or on if it is empty
1$:     scf
        ret
