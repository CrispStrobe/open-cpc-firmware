; SPDX-License-Identifier: BSD-3-Clause
; Open CPC firmware: a lower ROM for the Amstrad CPC 6128 written from the
; published hardware and firmware-interface documentation only (see
; PROVENANCE.md). No Amstrad or Locomotive code, table or font is used.
;
; Milestone 0: boot, mode 1 screen, own font, keyboard scan, text output,
; and the documented jumpblock addresses for the entries implemented so far.
; Unimplemented jumpblock entries return immediately.

        .module cpcfw
        .area   _ROM (ABS)

; ---- RAM used by the firmware (below the jumpblock) -----------------------
cur_x           = 0xB800        ; text cursor column 0..39
cur_y           = 0xB801        ; text cursor row 0..24
key_prev        = 0xB810        ; 10 matrix columns, previous scan (active low)
key_now         = 0xB820        ; 10 matrix columns, current scan
JUMPBLOCK       = 0xBB00        ; 256 three-byte entries up to 0xBDFF

; ---- documented jumpblock entries implemented here -------------------------
KM_WAIT_CHAR    = 0xBB06
KM_READ_CHAR    = 0xBB09
TXT_OUTPUT      = 0xBB5A
TXT_WR_CHAR     = 0xBB5D
TXT_CLEAR_WIN   = 0xBB6C
TXT_SET_CURSOR  = 0xBB75
SCR_SET_MODE    = 0xBC0E
SCR_SET_INK     = 0xBC32
SCR_SET_BORDER  = 0xBC38

        .org    0x0000
        di
        jp      boot

        .org    0x0038          ; IM 1 interrupt: nothing to do yet
        ei
        ret

        .org    0x0100
boot:
        di
        im      1
        ld      sp, #0xC000
        ld      bc, #0x7FC0     ; gate array: default RAM configuration
        out     (c), c
        ld      bc, #0x7F89     ; mode 1, lower ROM on, upper ROM off
        out     (c), c
        ld      b, #1           ; border: firmware colour 1 (blue)
        call    scr_set_border
        xor     a               ; ink 0: blue
        ld      b, #1
        call    scr_set_ink
        ld      a, #1           ; ink 1: bright yellow
        ld      b, #24
        call    scr_set_ink
        ; CRTC: 40 x 25 characters, 8 lines each, screen at 0xC000
        ld      hl, #crtc_values
        ld      d, #0
crtc_loop:
        ld      b, #0xBC
        out     (c), d
        ld      b, #0xBD
        ld      a, (hl)
        out     (c), a
        inc     hl
        inc     d
        ld      a, d
        cp      #14
        jr      nz, crtc_loop
        call    clear_screen
        ld      hl, #key_prev
        ld      b, #10
init_keys:
        ld      (hl), #0xFF
        inc     hl
        djnz    init_keys
        call    install_jumpblock
        ld      hl, #banner
        call    print_str
main_loop:                      ; echo typed keys through the jumpblock
        call    KM_WAIT_CHAR
        call    TXT_OUTPUT
        jr      main_loop

crtc_values:
        .db     63, 40, 46, 0x8E, 38, 0, 25, 30, 0, 7, 0, 0, 0x30, 0x00

banner:
        .ascii  "Open CPC firmware (Brickwright)"
        .db     13
        .ascii  "Ready"
        .db     13, 0

; ---- jumpblock -------------------------------------------------------------
install_jumpblock:
        ld      hl, #JUMPBLOCK
        ld      b, #0           ; 256 entries
jb_fill:
        ld      (hl), #0xC3     ; JP unimplemented
        inc     hl
        ld      (hl), #<unimplemented
        inc     hl
        ld      (hl), #>unimplemented
        inc     hl
        djnz    jb_fill
        ld      hl, #jb_table
jb_set:
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        inc     hl
        ld      a, e
        or      d
        ret     z
        inc     de              ; skip the JP opcode
        ld      a, (hl)
        ld      (de), a
        inc     hl
        inc     de
        ld      a, (hl)
        ld      (de), a
        inc     hl
        jr      jb_set
jb_table:
        .dw     KM_WAIT_CHAR, km_wait_char
        .dw     KM_READ_CHAR, km_read_char
        .dw     TXT_OUTPUT, txt_output
        .dw     TXT_WR_CHAR, txt_wr_char
        .dw     TXT_CLEAR_WIN, txt_clear_window
        .dw     TXT_SET_CURSOR, txt_set_cursor
        .dw     SCR_SET_MODE, scr_set_mode
        .dw     SCR_SET_INK, scr_set_ink
        .dw     SCR_SET_BORDER, scr_set_border
        .dw     0
unimplemented:
        ret

; ---- keyboard ----------------------------------------------------------------
; Read all 10 matrix columns into key_now (bit = 0 means pressed).
scan_matrix:
        ld      bc, #0xF782     ; PPI: port A out, port C out
        out     (c), c
        ld      bc, #0xF40E     ; port A = sound chip register 14 (I/O port A)
        out     (c), c
        ld      bc, #0xF6C0     ; latch the register number
        out     (c), c
        ld      bc, #0xF600
        out     (c), c
        ld      bc, #0xF792     ; PPI: port A in
        out     (c), c
        ld      hl, #key_now
        ld      e, #0x40        ; sound chip read + column 0
sm_col:
        ld      b, #0xF6
        out     (c), e
        ld      b, #0xF4
        in      a, (c)
        ld      (hl), a
        inc     hl
        inc     e
        ld      a, e
        cp      #0x4A
        jr      nz, sm_col
        ld      bc, #0xF782
        out     (c), c
        ld      bc, #0xF600
        out     (c), c
        ret

; KM READ CHAR: carry set and A = character if a key went down since the
; last call; carry clear if none.
km_read_char:
        push    bc
        push    de
        push    hl
        call    scan_matrix
        ld      hl, #key_prev
        ld      de, #key_now
        ld      c, #0
krc_col:
        ld      a, (de)
        cpl
        and     (hl)            ; bits that were up and are now down
        ld      b, a
        ld      a, (de)
        ld      (hl), a
        ld      a, b
        or      a
        jr      nz, krc_found
        inc     hl
        inc     de
        inc     c
        ld      a, c
        cp      #10
        jr      nz, krc_col
krc_none:
        pop     hl
        pop     de
        pop     bc
        or      a               ; carry clear
        ret
krc_found:
        ld      d, #0           ; line = lowest set bit of b
krc_bit:
        srl     b
        jr      c, krc_have
        inc     d
        jr      krc_bit
krc_have:
        ld      a, c            ; index = column * 8 + line
        add     a, a
        add     a, a
        add     a, a
        add     a, d
        ld      e, a
        ld      d, #0
        ld      hl, #keymap_plain
        ld      a, (key_now + SHIFT_COL)
        bit     SHIFT_BIT, a
        jr      nz, krc_lookup
        ld      hl, #keymap_shift
krc_lookup:
        add     hl, de
        ld      a, (hl)
        or      a
        jr      z, krc_none     ; a modifier or unmapped position
        pop     hl
        pop     de
        pop     bc
        scf
        ret

; KM WAIT CHAR: wait for a character, return it in A.
km_wait_char:
        call    km_read_char
        jr      nc, km_wait_char
        ret

; ---- text ------------------------------------------------------------------
; TXT OUTPUT: print A, obeying CR, LF, backspace and delete.
txt_output:
        push    af
        push    bc
        push    de
        push    hl
        cp      #13
        jr      z, to_newline
        cp      #10
        jr      z, to_linefeed
        cp      #0x7F
        jr      z, to_delete
        cp      #8
        jr      z, to_back
        call    draw_char
to_advance:
        ld      a, (cur_x)
        inc     a
        ld      (cur_x), a
        cp      #40
        jr      c, to_done
to_newline:
        xor     a
        ld      (cur_x), a
to_linefeed:
        ld      a, (cur_y)
        inc     a
        cp      #25
        jr      c, to_sety
        call    scroll_up
        ld      a, #24
to_sety:
        ld      (cur_y), a
        jr      to_done
to_delete:
        ld      a, (cur_x)
        or      a
        jr      z, to_done
        dec     a
        ld      (cur_x), a
        ld      a, #0x20
        call    draw_char
        jr      to_done
to_back:
        ld      a, (cur_x)
        or      a
        jr      z, to_done
        dec     a
        ld      (cur_x), a
to_done:
        pop     hl
        pop     de
        pop     bc
        pop     af
        ret

; TXT WR CHAR: draw A at the cursor without obeying control codes.
txt_wr_char:
        push    af
        push    bc
        push    de
        push    hl
        call    draw_char
        jr      to_advance

; TXT CLEAR WINDOW: clear the screen and home the cursor.
txt_clear_window:
        push    af
        push    bc
        push    de
        push    hl
        call    clear_screen
        jr      to_done

; TXT SET CURSOR: H = column, L = row, both counted from 1.
txt_set_cursor:
        push    af
        ld      a, h
        dec     a
        ld      (cur_x), a
        ld      a, l
        dec     a
        ld      (cur_y), a
        pop     af
        ret

; Draw character A at the cursor in pen 1 on paper 0 (mode 1).
draw_char:
        ld      l, a
        ld      h, #0
        add     hl, hl
        add     hl, hl
        add     hl, hl
        ld      de, #font
        add     hl, de
        ex      de, hl          ; DE = glyph
        ld      a, (cur_y)      ; HL = 0xC000 + row * 80 + column * 2
        ld      l, a
        ld      h, #0
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        push    hl
        add     hl, hl
        add     hl, hl
        pop     bc
        add     hl, bc
        ld      a, (cur_x)
        add     a, a
        ld      c, a
        ld      b, #0
        add     hl, bc
        ld      bc, #0xC000
        add     hl, bc
        ld      b, #8
dc_row:
        ld      a, (de)         ; left four pixels: pen 1 bits are 7..4
        and     #0xF0
        ld      (hl), a
        inc     hl
        ld      a, (de)         ; right four pixels
        rlca
        rlca
        rlca
        rlca
        and     #0xF0
        ld      (hl), a
        dec     hl
        inc     de
        ld      a, h            ; next pixel line is 0x800 further
        add     a, #0x08
        ld      h, a
        djnz    dc_row
        ret

clear_screen:
        ld      hl, #0xC000
        ld      de, #0xC001
        ld      bc, #0x3FFF
        ld      (hl), #0
        ldir
        xor     a
        ld      (cur_x), a
        ld      (cur_y), a
        ret

; Scroll the 25 text rows up by one: each of the 8 pixel-line banks moves
; 24 rows of 80 bytes up, then its last row is cleared.
scroll_up:
        ld      a, #0xC0
su_bank:
        push    af
        ld      h, a
        ld      l, #80
        ld      d, a
        ld      e, #0
        ld      bc, #1920
        ldir
        ld      h, d
        ld      l, e
        inc     de
        ld      (hl), #0
        ld      bc, #79
        ldir
        pop     af
        add     a, #0x08
        jr      nz, su_bank     ; 0xF8 + 8 wraps to 0: done
        ret

print_str:
        ld      a, (hl)
        or      a
        ret     z
        call    txt_output
        inc     hl
        jr      print_str

; ---- screen ------------------------------------------------------------------
; SCR SET MODE: A = 0, 1 or 2; clears the screen.
scr_set_mode:
        push    af
        push    bc
        and     #3
        or      #0x88           ; lower ROM on, upper ROM off
        ld      bc, #0x7F00
        out     (c), a
        push    de
        push    hl
        call    clear_screen
        pop     hl
        pop     de
        pop     bc
        pop     af
        ret

; SCR SET INK: A = ink, B = firmware colour (C, the flash colour, is ignored).
scr_set_ink:
        push    af
        push    bc
        push    hl
        ld      c, a
        jr      set_colour
; SCR SET BORDER: B = firmware colour.
scr_set_border:
        push    af
        push    bc
        push    hl
        ld      c, #0x10
set_colour:
        ld      a, b
        cp      #27
        jr      c, sc_ok
        xor     a
sc_ok:
        ld      hl, #hw_colours
        add     a, l
        ld      l, a
        jr      nc, sc_nc
        inc     h
sc_nc:
        ld      a, (hl)
        or      #0x40
        ld      b, #0x7F
        out     (c), c          ; select the pen (or the border)
        out     (c), a          ; set its hardware colour
        pop     hl
        pop     bc
        pop     af
        ret

; Firmware colour numbers 0..26 to gate-array hardware colour numbers, as
; listed in the published colour table.
hw_colours:
        .db     0x14, 0x04, 0x15, 0x1C, 0x18, 0x1D, 0x0C, 0x05, 0x0D
        .db     0x16, 0x06, 0x17, 0x1E, 0x00, 0x1F, 0x0E, 0x07, 0x0F
        .db     0x12, 0x02, 0x13, 0x1A, 0x19, 0x1B, 0x0A, 0x03, 0x0B

        .include "build/keymap.inc"
font:
        .include "build/font.inc"
