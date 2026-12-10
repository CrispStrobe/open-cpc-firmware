; printer.s -- the Centronics port, included by firmware.s: MC RESET
; PRINTER, MC PRINT CHAR, MC BUSY PRINTER, MC SEND PRINTER, MC PRINT
; TRANSLATION and the MC WAIT PRINTER indirection. The port is published
; hardware: data bits 0-6 and the strobe (bit 7) written to &EFxx, busy on
; PPI port B bit 6.

prn_table       = 0xB89A        ; 2: the translation table (0: none)

; MC RESET PRINTER: no translation; the indirection back to its default.
mc_reset_printer:
        push    hl
        ld      hl, #0
        ld      (prn_table), hl
        ld      hl, #mc_wait_printer
        ld      (MC_WAIT_PRINTER + 1), hl
        pop     hl
        ret

; MC PRINT TRANSLATION: HL = a table: a count (up to 20), then pairs of
; character and replacement (&FF: do not print). Carry true if accepted.
mc_print_translation:
        ld      a, (hl)
        cp      #21
        ret     nc
        ld      (prn_table), hl
        scf
        ret

; MC BUSY PRINTER: carry true if the printer is busy.
mc_busy_printer:
        push    bc
        ld      b, #0xF5
        in      a, (c)
        pop     bc
        rla                     ; bit 6 -> carry
        rla
        ret

; MC SEND PRINTER: A = a character, sent with a strobe pulse. Carry true.
mc_send_printer:
        push    bc
        push    af
        and     #0x7F
        ld      b, #0xEF
        out     (c), a
        or      #0x80
        out     (c), a
        and     #0x7F
        out     (c), a
        pop     af
        pop     bc
        scf
        ret

; MC WAIT PRINTER (indirection): send A once the printer is not busy;
; carry false if it stayed busy for about 0.4 s.
mc_wait_printer:
        push    bc
        push    de
        ld      de, #0x2000
1$:     call    mc_busy_printer
        jr      nc, 2$
        dec     de
        ld      a, d
        or      e
        jr      nz, 1$
        pop     de
        pop     bc
        ret                     ; carry false: timed out
2$:     pop     de
        pop     bc
        jp      mc_send_printer

; MC PRINT CHAR: A = a character, translated, then through MC WAIT PRINTER.
; Carry true if it was sent (or translated to nothing).
mc_print_char:
        push    bc
        push    hl
        ld      hl, (prn_table)
        ld      b, a
        ld      a, h
        or      l
        ld      a, b
        jr      z, 3$
        ld      c, (hl)         ; the count
        inc     hl
1$:     ld      a, c
        or      a
        ld      a, b
        jr      z, 3$
        ld      a, (hl)
        inc     hl
        cp      b
        jr      z, 2$
        inc     hl
        dec     c
        jr      1$
2$:     ld      a, (hl)         ; the replacement
        cp      #0xFF
        jr      nz, 3$
        pop     hl              ; nothing to print
        pop     bc
        scf
        ret
3$:     pop     hl
        pop     bc
        jp      MC_WAIT_PRINTER
