; SPDX-License-Identifier: BSD-3-Clause
; Open CPC firmware: a lower ROM for the Amstrad CPC 6128 written from the
; published hardware and firmware-interface documentation only (see
; PROVENANCE.md). No Amstrad or Locomotive code, table or font is used.
;
; Milestone 1: boot, mode 1 screen, own font, keyboard scan, text output,
; 300 Hz interrupt time base, graphics lines and points, and start-up of a
; foreground ROM in upper ROM slot 0. The jumpblock carries the documented
; addresses of the entries implemented so far; the rest return immediately.

        .module cpcfw
        .area   _ROM (ABS)

; ---- RAM used by the firmware (below the jumpblock) -----------------------
cur_x           = 0xB800        ; text cursor column 0..39
cur_y           = 0xB801        ; text cursor row 0..24
key_prev        = 0xB810        ; 10 matrix columns, previous scan (active low)
key_now         = 0xB820        ; 10 matrix columns, current scan
key_pend        = 0xB82A        ; key index seen going down, 0xFF if none
key_pend_time   = 0xB82B        ; low byte of the tick count when it was seen
ga_config       = 0xB802        ; last mode/ROM byte written to the gate array
ga_saved        = 0xB803        ; ROM state saved around screen reads
time            = 0xB804        ; 32-bit count of 300 Hz interrupts
gra_x           = 0xB830        ; graphics position, user coordinates
gra_y           = 0xB832
gra_pen         = 0xB834
lx0             = 0xB840        ; line drawing state, pixel coordinates
ly0             = 0xB842
lx1             = 0xB844
ly1             = 0xB846
ldx             = 0xB848
ldy             = 0xB84A
lsx             = 0xB84C
lsy             = 0xB84E
lerr            = 0xB850
le2             = 0xB852
snd_div         = 0xB854        ; 300 Hz -> 100 Hz divider
snd_dur         = 0xB856        ; 3 x 16-bit remaining durations (1/100 s)
txt_pen         = 0xB860        ; text pen and paper (mode 1: 0..3)
txt_paper       = 0xB861
txt_mask        = 0xB862        ; pen byte XOR paper byte
txt_fill        = 0xB863        ; paper byte: every pixel in the paper ink
JUMPBLOCK       = 0xBB00        ; 256 three-byte entries up to 0xBDFF

; ---- documented jumpblock entries implemented here -------------------------
KM_WAIT_CHAR    = 0xBB06
KM_READ_CHAR    = 0xBB09
TXT_OUTPUT      = 0xBB5A
TXT_WR_CHAR     = 0xBB5D
TXT_CLEAR_WIN   = 0xBB6C
TXT_SET_CURSOR  = 0xBB75
TXT_GET_CURSOR  = 0xBB78
TXT_SET_PEN     = 0xBB90
TXT_SET_PAPER   = 0xBB96
KM_TEST_KEY     = 0xBB1E
SCR_SET_MODE    = 0xBC0E
SCR_SET_INK     = 0xBC32
SCR_SET_BORDER  = 0xBC38
GRA_MOVE_ABS    = 0xBBC0
GRA_SET_PEN     = 0xBBDE
GRA_PLOT_ABS    = 0xBBEA
GRA_LINE_ABS    = 0xBBF6
KL_TIME_PLEASE  = 0xBD0D
SOUND_QUEUE     = 0xBCAA

        .org    0x0000
        di
        jp      boot

        .org    0x0038          ; IM 1 interrupt, 300 times a second
        push    af
        push    hl
        ld      hl, (time)
        inc     hl
        ld      (time), hl
        ld      a, h
        or      l
        jr      nz, irq_done
        ld      hl, (time + 2)
        inc     hl
        ld      (time + 2), hl
irq_done:
        ld      hl, #snd_div    ; every third tick: count sound durations down
        dec     (hl)
        jr      nz, irq_out
        ld      (hl), #3
        push    bc
        push    de
        call    sound_tick
        pop     de
        pop     bc
irq_out:
        pop     hl
        pop     af
        ei
        ret

        .org    0x0100
boot:
        di
        im      1
        ld      sp, #0xC000
        ld      bc, #0x7FC0     ; gate array: default RAM configuration
        out     (c), c
        ld      a, #0x89        ; mode 1, lower ROM on, upper ROM off
        call    set_config
        ld      hl, #0
        ld      (time), hl
        ld      (time + 2), hl
        ld      (gra_x), hl
        ld      (gra_y), hl
        ld      a, #1
        ld      (gra_pen), a
        ld      (txt_pen), a    ; text: pen 1 on paper 0
        xor     a
        ld      (txt_paper), a
        call    txt_colours
        ld      bc, #0xF782     ; PPI: port A out (sound chip data), B in, C out
        out     (c), c
        call    sound_init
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
        ld      a, #0xFF
        ld      (key_pend), a
        call    install_jumpblock
        ei
        ; A foreground ROM in upper slot 0 (type byte 0 at &C000, entry JP at
        ; &C006) takes over, with both ROMs enabled.
        ld      bc, #0xDF00
        out     (c), c
        ld      a, #0x81        ; mode 1, lower and upper ROM on
        call    set_config
        ld      a, (0xC000)
        and     #0x7F
        jr      nz, no_upper
        ld      a, (0xC006)
        cp      #0xC3
        jp      z, 0xC006
no_upper:
        ld      a, #0x89
        call    set_config
        ld      hl, #banner
        call    print_str
main_loop:                      ; echo typed keys through the jumpblock
        call    KM_WAIT_CHAR
        call    TXT_OUTPUT
        cp      #13             ; RETURN: carriage return plus line feed
        jr      nz, main_loop
        ld      a, #10
        call    TXT_OUTPUT
        jr      main_loop

crtc_values:
        .db     63, 40, 46, 0x8E, 38, 0, 25, 30, 0, 7, 0, 0, 0x30, 0x00

banner:
        .ascii  "Open CPC firmware (Brickwright)"
        .db     13, 10
        .ascii  "Ready"
        .db     13, 10, 0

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
        .dw     TXT_GET_CURSOR, txt_get_cursor
        .dw     TXT_SET_PEN, txt_set_pen
        .dw     TXT_SET_PAPER, txt_set_paper
        .dw     KM_TEST_KEY, km_test_key
        .dw     SCR_SET_MODE, scr_set_mode
        .dw     SCR_SET_INK, scr_set_ink
        .dw     SCR_SET_BORDER, scr_set_border
        .dw     GRA_MOVE_ABS, gra_move_abs
        .dw     GRA_SET_PEN, gra_set_pen
        .dw     GRA_PLOT_ABS, gra_plot_abs
        .dw     GRA_LINE_ABS, gra_line_abs
        .dw     KL_TIME_PLEASE, kl_time_please
        .dw     SOUND_QUEUE, sound_queue
        .dw     0
unimplemented:
        ret

; ---- keyboard ----------------------------------------------------------------
; Read all 10 matrix columns into key_now (bit = 0 means pressed).
scan_matrix:
        di                      ; the interrupt also drives the sound chip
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
        ei
        ret

; KM READ CHAR: carry set and A = character if a key went down since the
; last call; carry clear if none. A key is reported once it has stayed down
; across a 300 Hz tick, and Shift is read at that moment, so a modifier that
; shows up a scan later still applies.
km_read_char:
        push    bc
        push    de
        push    hl
        call    scan_matrix
        ld      a, (key_pend)
        cp      #0xFF
        jr      z, krc_detect
        ld      c, a            ; pending index
        ld      a, (time)
        ld      hl, #key_pend_time
        cp      (hl)
        jr      z, krc_none     ; not yet a tick older
        ld      a, #0xFF
        ld      (key_pend), a
        ld      a, c            ; still down? column = index / 8, line = index & 7
        call    key_is_down
        jr      z, krc_detect
        ld      e, c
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
        jr      z, krc_none
        pop     hl
        pop     de
        pop     bc
        scf
        ret
krc_detect:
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
        add     hl, de
        ld      a, (hl)
        or      a
        jr      z, krc_none     ; a modifier or unmapped position
        ld      a, e
        ld      (key_pend), a
        ld      a, (time)
        ld      (key_pend_time), a
        jr      krc_none

; Z clear if the key with index A (column * 8 + line) is down in key_now.
key_is_down:
        push    bc
        push    hl
        ld      c, a
        srl     a
        srl     a
        srl     a
        ld      hl, #key_now
        add     a, l
        ld      l, a
        jr      nc, kid_nc
        inc     h
kid_nc:
        ld      a, c
        and     #7
        ld      b, a
        ld      a, (hl)
        inc     b
kid_shift:
        dec     b
        jr      z, kid_bit
        rrca
        jr      kid_shift
kid_bit:
        cpl
        and     #1
        pop     hl
        pop     bc
        ret

; KM TEST KEY: A = key number (column * 8 + line). Returns Z clear if the
; key is down, and C = &20 while Shift is held (B is preserved).
km_test_key:
        push    de
        push    hl
        push    bc
        ld      d, a            ; key number (scan_matrix leaves D alone)
        call    scan_matrix
        ld      a, d
        srl     a
        srl     a
        srl     a
        ld      e, a            ; column
        ld      a, d
        and     #7
        ld      b, a            ; line
        ld      d, #0
        ld      hl, #key_now
        add     hl, de
        ld      a, (hl)
        inc     b
ktk_shift:
        dec     b
        jr      z, ktk_bit
        rrca
        jr      ktk_shift
ktk_bit:
        cpl                     ; pressed keys read as 0
        and     #1
        ld      h, a
        ld      a, (key_now + SHIFT_COL)
        cpl
        and     #(1 << SHIFT_BIT)
        ld      c, a
        ld      a, h
        pop     hl              ; the caller's BC
        ld      b, h
        pop     hl
        pop     de
        or      a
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
        jr      z, to_return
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
to_return:                      ; CR: back to the left margin only
        xor     a
        ld      (cur_x), a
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

; TXT GET CURSOR: H = column, L = row, both counted from 1.
txt_get_cursor:
        push    af
        ld      a, (cur_x)
        inc     a
        ld      h, a
        ld      a, (cur_y)
        inc     a
        ld      l, a
        pop     af
        ret

; Draw character A at the cursor in the text pen on the text paper (mode 1).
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
        ld      a, (de)         ; left four pixels: glyph bits 7..4
        and     #0xF0
        ld      c, a
        rrca
        rrca
        rrca
        rrca
        or      c               ; the four bits in both nibbles
        call    dc_colour
        ld      (hl), a
        inc     hl
        ld      a, (de)         ; right four pixels: glyph bits 3..0
        and     #0x0F
        ld      c, a
        rlca
        rlca
        rlca
        rlca
        or      c
        call    dc_colour
        ld      (hl), a
        dec     hl
        inc     de
        ld      a, h            ; next pixel line is 0x800 further
        add     a, #0x08
        ld      h, a
        djnz    dc_row
        ret

; A = glyph pixels (set bits) -> mode 1 byte: set pixels in the pen,
; clear ones in the paper. paper ^ ((pen ^ paper) & pixels). Uses C.
dc_colour:
        ld      c, a
        ld      a, (txt_mask)
        and     c
        ld      c, a
        ld      a, (txt_fill)
        xor     c
        ret

; TXT SET PEN: A = pen. TXT SET PAPER: A = paper. Mode 1 has pens 0..3; the
; number is masked to that range.
txt_set_pen:
        push    af
        push    bc
        and     #3
        ld      (txt_pen), a
        jr      txt_set_done
txt_set_paper:
        push    af
        push    bc
        and     #3
        ld      (txt_paper), a
txt_set_done:
        call    txt_colours
        pop     bc
        pop     af
        ret
; Recompute the drawing bytes from txt_pen and txt_paper.
txt_colours:
        ld      a, (txt_pen)
        call    pen_byte
        ld      b, a
        ld      a, (txt_paper)
        call    pen_byte
        ld      (txt_fill), a
        xor     b
        ld      (txt_mask), a
        ret
; A = pen 0..3 -> mode 1 byte with all four pixels in that pen: bit 0 of
; the pen is bits 7..4, bit 1 is bits 3..0. Uses C.
pen_byte:
        ld      c, #0
        rrca
        jr      nc, pb_hi
        ld      c, #0xF0
pb_hi:
        rrca
        ld      a, c
        ret     nc
        or      #0x0F
        ret

clear_screen:                   ; LDIR reads back what it writes, so the
        call    rom_off         ; upper ROM must be out of the way
        ld      hl, #0xC000
        ld      de, #0xC001
        ld      bc, #0x3FFF
        ld      a, (txt_fill)   ; the paper ink
        ld      (hl), a
        ldir
        call    rom_restore
        xor     a
        ld      (cur_x), a
        ld      (cur_y), a
        ret

; Scroll the 25 text rows up by one: each of the 8 pixel-line banks moves
; 24 rows of 80 bytes up, then its last row is cleared.
scroll_up:
        call    rom_off         ; screen reads must not see the upper ROM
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
        ld      a, (txt_fill)   ; new bottom row in the paper ink
        ld      (hl), a
        ld      bc, #79
        ldir
        pop     af
        add     a, #0x08
        jr      nz, su_bank     ; 0xF8 + 8 wraps to 0: done
        jp      rom_restore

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
        ld      b, a
        ld      a, (ga_config)  ; keep the ROM enables
        and     #0xFC
        or      b
        call    set_config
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

; ---- sound ------------------------------------------------------------------
; Write A to sound chip register C (through PPI port A, control on port C).
psg_write:
        push    bc
        ld      b, #0xF4        ; register number
        out     (c), c
        ld      bc, #0xF6C0     ; latch address
        out     (c), c
        ld      bc, #0xF600
        out     (c), c
        ld      b, #0xF4        ; data
        out     (c), a
        ld      bc, #0xF680     ; write
        out     (c), c
        ld      bc, #0xF600
        out     (c), c
        pop     bc
        ret

sound_init:
        ld      hl, #0
        ld      (snd_dur), hl
        ld      (snd_dur + 2), hl
        ld      (snd_dur + 4), hl
        ld      a, #3
        ld      (snd_div), a
        ld      c, #7           ; mixer: tones on, noise off, I/O port A input
        ld      a, #0x38
        call    psg_write
        xor     a
        ld      c, #8
        call    psg_write
        inc     c
        call    psg_write
        inc     c
        jp      psg_write

; Interrupt part: count each playing channel down; silence it at zero.
sound_tick:
        ld      hl, #snd_dur
        ld      c, #8           ; volume register of channel A
st_loop:
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        ld      a, d
        or      e
        jr      z, st_next
        dec     de
        ld      (hl), d
        dec     hl
        ld      (hl), e
        inc     hl
        ld      a, d
        or      e
        jr      nz, st_next
        xor     a
        call    psg_write
st_next:
        inc     hl
        inc     c
        ld      a, c
        cp      #11
        jr      nz, st_loop
        ret

; SOUND QUEUE: HL = 9-byte sound block (channel bits, amplitude envelope,
; tone envelope, tone period (2), noise period, start volume, duration (2,
; 1/100 s)). Plays at once on every channel named in bits 0-2 that is free;
; carry clear (nothing played) if a named channel is still busy. Envelopes
; and noise are not implemented yet.
sound_queue:
        push    bc
        push    de
        push    hl
        push    ix
        push    hl
        pop     ix
        di
        ld      a, 0(ix)        ; busy check first
        ld      hl, #snd_dur
        ld      b, #3
sq_check:
        rrca
        jr      nc, sq_free
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        dec     hl
        ld      c, a
        ld      a, d
        or      e
        ld      a, c
        jr      nz, sq_busy
sq_free:
        inc     hl
        inc     hl
        djnz    sq_check
        ld      a, 0(ix)
        ld      hl, #snd_dur
        ld      c, #0           ; channel index
sq_play:
        rrca
        jr      nc, sq_skip
        push    af
        ld      e, 7(ix)        ; duration
        ld      d, 8(ix)
        ld      a, d
        or      e
        jr      nz, sq_dur
        ld      e, #1
sq_dur:
        ld      (hl), e
        inc     hl
        ld      (hl), d
        dec     hl
        push    bc              ; tone period -> registers 2c, 2c+1
        ld      a, c
        add     a, a
        ld      c, a
        ld      a, 3(ix)
        call    psg_write
        inc     c
        ld      a, 4(ix)
        and     #0x0F
        call    psg_write
        pop     bc
        push    bc              ; volume -> register 8 + c
        ld      a, c
        add     a, #8
        ld      c, a
        ld      a, 6(ix)
        and     #0x0F
        call    psg_write
        pop     bc
        pop     af
sq_skip:
        inc     hl
        inc     hl
        inc     c
        ld      b, a
        ld      a, c
        cp      #3
        ld      a, b
        jr      nz, sq_play
        ei
        scf
        jr      sq_out
sq_busy:
        ei
        or      a
sq_out:
        pop     ix
        pop     hl
        pop     de
        pop     bc
        ret

; ---- gate array state -------------------------------------------------------
set_config:                     ; A = mode/ROM byte (0x80 | flags | mode)
        push    bc
        ld      (ga_config), a
        ld      b, #0x7F
        out     (c), a
        pop     bc
        ret
rom_off:                        ; disable the upper ROM, remember the state
        push    af
        ld      a, (ga_config)
        ld      (ga_saved), a
        or      #0x08
        call    set_config
        pop     af
        ret
rom_restore:
        push    af
        ld      a, (ga_saved)
        call    set_config
        pop     af
        ret

; ---- time -------------------------------------------------------------------
; KL TIME PLEASE: DEHL = number of 1/300 s ticks since start.
kl_time_please:
        di
        ld      hl, (time)
        ld      de, (time + 2)
        ei
        ret

; ---- graphics (mode 1, user coordinates 0..639 x 0..399, origin bottom left)
gra_move_abs:                   ; DE = x, HL = y
        ld      (gra_x), de
        ld      (gra_y), hl
        ret
gra_set_pen:                    ; A = pen
        ld      (gra_pen), a
        ret
gra_plot_abs:                   ; DE = x, HL = y
        push    af
        push    bc
        push    de
        push    hl
        ld      (gra_x), de
        ld      (gra_y), hl
        srl     d
        rr      e
        srl     h
        rr      l
        ld      (lx0), de
        ld      (ly0), hl
        call    rom_off
        call    plot_px
        call    rom_restore
        jp      gra_done
gra_line_abs:                   ; DE = x, HL = y: line from the current point
        push    af
        push    bc
        push    de
        push    hl
        push    hl
        push    de
        ld      hl, (gra_x)     ; start point in pixels
        srl     h
        rr      l
        ld      (lx0), hl
        ld      hl, (gra_y)
        srl     h
        rr      l
        ld      (ly0), hl
        pop     de              ; end point
        pop     hl
        ld      (gra_x), de
        ld      (gra_y), hl
        srl     d
        rr      e
        srl     h
        rr      l
        ld      (lx1), de
        ld      (ly1), hl
        ; dx = |x1 - x0|, sx = sign
        ex      de, hl          ; HL = x1
        ld      de, (lx0)
        or      a
        sbc     hl, de
        ld      bc, #1
        jr      nc, gl_dxpos
        ex      de, hl
        ld      hl, #0
        or      a
        sbc     hl, de
        ld      bc, #0xFFFF
gl_dxpos:
        ld      (ldx), hl
        ld      (lsx), bc
        ; dy = -|y1 - y0|, sy = sign
        ld      hl, (ly1)
        ld      de, (ly0)
        or      a
        sbc     hl, de
        ld      bc, #1
        jr      nc, gl_dypos
        ex      de, hl
        ld      hl, #0
        or      a
        sbc     hl, de
        ld      bc, #0xFFFF
gl_dypos:
        ex      de, hl          ; DE = |dy|
        ld      hl, #0
        or      a
        sbc     hl, de
        ld      (ldy), hl
        ld      (lsy), bc
        ld      de, (ldx)       ; err = dx + dy
        add     hl, de
        ld      (lerr), hl
        call    rom_off
gl_loop:
        call    plot_px
        ld      hl, (lx0)
        ld      de, (lx1)
        or      a
        sbc     hl, de
        jr      nz, gl_step
        ld      hl, (ly0)
        ld      de, (ly1)
        or      a
        sbc     hl, de
        jr      z, gl_end
gl_step:
        ld      hl, (lerr)      ; e2 = 2 * err
        add     hl, hl
        ld      (le2), hl
        ld      de, (ldy)       ; e2 >= dy: step x
        or      a
        sbc     hl, de
        bit     7, h
        jr      nz, gl_noxstep
        ld      hl, (lerr)
        add     hl, de
        ld      (lerr), hl
        ld      hl, (lx0)
        ld      de, (lsx)
        add     hl, de
        ld      (lx0), hl
gl_noxstep:
        ld      hl, (ldx)       ; e2 <= dx: step y
        ld      de, (le2)
        or      a
        sbc     hl, de
        bit     7, h
        jr      nz, gl_loop
        ld      hl, (lerr)
        ld      de, (ldx)
        add     hl, de
        ld      (lerr), hl
        ld      hl, (ly0)
        ld      de, (lsy)
        add     hl, de
        ld      (ly0), hl
        jr      gl_loop
gl_end:
        call    rom_restore
gra_done:
        pop     hl
        pop     de
        pop     bc
        pop     af
        ret

; Set pixel (lx0, ly0), 0..319 x 0..199 from the bottom, to gra_pen.
; Off-screen points are ignored. Upper ROM must be off.
plot_px:
        ld      hl, (lx0)
        bit     7, h
        ret     nz
        ld      de, #320
        or      a
        sbc     hl, de
        ret     nc
        ld      hl, (ly0)
        bit     7, h
        ret     nz
        ld      de, #200
        or      a
        sbc     hl, de
        ret     nc
        ld      a, (ly0)        ; screen row from the top
        ld      c, a
        ld      a, #199
        sub     c
        ld      c, a
        and     #7              ; pixel line within the character row
        add     a, a
        add     a, a
        add     a, a
        add     a, #0xC0
        ld      b, a            ; high byte of the bank base
        ld      a, c
        srl     a
        srl     a
        srl     a
        ld      l, a            ; character row * 80
        ld      h, #0
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        push    hl
        add     hl, hl
        add     hl, hl
        pop     de
        add     hl, de
        ld      a, h
        add     a, b
        ld      h, a
        ld      de, (lx0)       ; + x / 4
        srl     d
        rr      e
        srl     d
        rr      e
        add     hl, de
        ld      a, (lx0)        ; mask for pixel x & 3: bits 7|3 shifted right
        and     #3
        ld      b, a
        ld      a, #0x88
        inc     b
pp_mask:
        dec     b
        jr      z, pp_have
        rrca
        jr      pp_mask
pp_have:
        ld      c, a
        ld      a, (gra_pen)    ; pen bit 0 -> high nibble, bit 1 -> low nibble
        ld      d, #0
        bit     0, a
        jr      z, pp_b1
        ld      d, #0xF0
pp_b1:
        bit     1, a
        jr      z, pp_bits
        ld      e, a
        ld      a, d
        or      #0x0F
        ld      d, a
pp_bits:
        ld      a, d
        and     c
        ld      e, a
        ld      a, c
        cpl
        and     (hl)
        or      e
        ld      (hl), a
        ret

; Firmware colour numbers 0..26 to gate-array hardware colour numbers, as
; listed in the published colour table.
hw_colours:
        .db     0x14, 0x04, 0x15, 0x1C, 0x18, 0x1D, 0x0C, 0x05, 0x0D
        .db     0x16, 0x06, 0x17, 0x1E, 0x00, 0x1F, 0x0E, 0x07, 0x0F
        .db     0x12, 0x02, 0x13, 0x1A, 0x19, 0x1B, 0x0A, 0x03, 0x0B

        .include "build/keymap.inc"

; Brickwright extension: an emulator host may trap this address to serve a
; request block (files and the like). Without a host it simply returns, and
; the caller sees the status byte it preset.
        .org    0x3FF0
bw_host_call:
        ret

        .org    0x3800
font:
        .include "build/font.inc"
