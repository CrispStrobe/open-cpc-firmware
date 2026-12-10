; keytables.s -- the key translation tables in RAM, included by firmware.s:
; KM SET / GET TRANSLATE (no Shift or Control), SHIFT, CONTROL and KM SET /
; GET REPEAT. They start as the published defaults (tools/gen_tables.py:
; the letters, digits and signs of the keyboard map, the cursor keys &F0-&FB,
; the keypad's expansion tokens, Control with a letter 1-26). &FF is the
; ignore token.

km_tab_plain    = 0xBA06        ; 80 entries each, index = key number (after
                                ;   the high kernel's routines, up to &BAFF)
km_tab_shift    = 0xBA56
km_tab_ctrl     = 0xBAA6
km_repeat       = 0xBAF6        ; 10 bytes: bit set = the key may repeat
KM_KEYS         = 80

km_tables_init:
        push    bc
        push    de
        push    hl
        ld      hl, #keymap_tables      ; normal, shifted, control, repeat:
        ld      de, #km_tab_plain       ;   their RAM copies are in the same
        ld      bc, #keymap_end - keymap_tables ;   order (250 bytes)
        ldir
        pop     hl
        pop     de
        pop     bc
        ret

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
