; keytables.s -- the key translation tables in RAM, included by firmware.s:
; KM SET / GET TRANSLATE (no Shift or Control), SHIFT, CONTROL and KM SET /
; GET REPEAT. The normal and shifted tables start as this firmware's own
; keyboard map (tools/gen_tables.py); the control table gives the letters
; codes 1-26 and keeps ESC, RETURN and DEL. &FF is the ignore token.

km_tab_plain    = 0xBA06        ; 80 entries each, index = key number (after
                                ;   the high kernel's routines, up to &BAFF)
km_tab_shift    = 0xBA56
km_tab_ctrl     = 0xBAA6
km_repeat       = 0xBAF6        ; 10 bytes: bit set = the key may repeat
KM_KEYS         = 80

km_tables_init:
        push    af
        push    bc
        push    de
        push    hl
        ld      hl, #keymap_plain
        ld      de, #km_tab_plain
        call    1$
        ld      hl, #keymap_shift
        ld      de, #km_tab_shift
        call    1$
        ld      hl, #keymap_plain       ; control: letters 1-26, else ignore
        ld      de, #km_tab_ctrl
        ld      b, #KM_KEYS
3$:     ld      a, (hl)
        sub     #'a'
        cp      #26
        jr      nc, 4$
        inc     a
        jr      5$
4$:     ld      a, (hl)
        cp      #13
        jr      z, 5$
        cp      #0x7F
        jr      z, 5$
        cp      #0xFC
        jr      z, 5$
        ld      a, #0xFF
5$:     ld      (de), a
        inc     hl
        inc     de
        djnz    3$
        ld      hl, #km_repeat          ; every key repeats but ESC, RETURN,
        ld      b, #10                  ;   Shift and Control
6$:     ld      (hl), #0xFF
        inc     hl
        djnz    6$
        ld      hl, #km_rep_off
7$:     ld      a, (hl)
        cp      #0xFF
        jr      z, 8$
        ld      b, #0
        call    km_rep_set
        inc     hl
        jr      7$
8$:     pop     hl
        pop     de
        pop     bc
        pop     af
        ret
1$:     ld      b, #KM_KEYS             ; copy, 0 (no character) as &FF
2$:     ld      a, (hl)
        or      a
        jr      nz, 9$
        dec     a
9$:     ld      (de), a
        inc     hl
        inc     de
        djnz    2$
        ret
km_rep_off:
        .db     66, 18, SHIFT_COL * 8 + SHIFT_BIT, CTRL_COL * 8 + CTRL_BIT, 0xFF

; HL = entry A of the table at HL; carry false if A is not a key number
km_entry:
        cp      #KM_KEYS
        ret     nc
        push    de
        ld      e, a
        ld      d, #0
        add     hl, de
        pop     de
        scf
        ret

; KM SET TRANSLATE / SHIFT / CONTROL: A = key number, B = the value.
km_set_translate:
        ld      hl, #km_tab_plain
        jr      km_set
km_set_shift:
        ld      hl, #km_tab_shift
        jr      km_set
km_set_control:
        ld      hl, #km_tab_ctrl
km_set: call    km_entry
        ret     nc
        ld      (hl), b
        ret
; KM GET TRANSLATE / SHIFT / CONTROL: A = key number -> A = its value.
km_get_translate:
        ld      hl, #km_tab_plain
        jr      km_get
km_get_shift:
        ld      hl, #km_tab_shift
        jr      km_get
km_get_control:
        ld      hl, #km_tab_ctrl
km_get: call    km_entry
        ret     nc
        ld      a, (hl)
        ret

; KM SET REPEAT: A = key number, B = &FF may repeat, 0 may not.
km_set_repeat:
        cp      #KM_KEYS
        ret     nc
        push    hl
        call    km_rep_set
        pop     hl
        ret
km_rep_set:                     ; A = key, B = flag; A, B kept
        push    af
        push    bc
        push    de
        ld      d, b            ; the flag
        call    km_rep_bit      ; HL = byte, C = mask
        ld      a, d
        or      a
        ld      a, c
        jr      z, 1$
        or      (hl)
        jr      2$
1$:     cpl
        and     (hl)
2$:     ld      (hl), a
        pop     de
        pop     bc
        pop     af
        ret
; KM GET REPEAT: A = key number -> zero false if it may repeat.
km_get_repeat:
        cp      #KM_KEYS
        jr      c, 1$
        xor     a               ; not a key: zero true
        ret
1$:     push    bc
        push    hl
        call    km_rep_bit
        ld      a, (hl)
        and     c
        pop     hl
        pop     bc
        ret
km_rep_bit:                     ; A = key -> HL = its byte, C = its bit (B corrupt)
        push    de
        push    af
        and     #7
        ld      b, a
        ld      c, #1
        jr      z, 2$
1$:     sla     c
        djnz    1$
2$:     pop     af
        rrca
        rrca
        rrca
        and     #0x1F
        ld      e, a
        ld      d, #0
        ld      hl, #km_repeat
        add     hl, de
        pop     de
        ret
