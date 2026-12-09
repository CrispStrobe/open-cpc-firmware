; SPDX-License-Identifier: BSD-3-Clause
; Open CPC firmware: a lower ROM for the Amstrad CPC 6128 written from the
; published hardware and firmware-interface documentation only (see
; PROVENANCE.md). No Amstrad or Locomotive code, table or font is used.
;
; Boot, the three screen modes (text in a window with the documented control
; codes, a cursor blob, graphics points and lines), its own font, keyboard
; scan, 300 Hz interrupt time base, a sound queue with amplitude and tone
; envelopes and noise, and start-up of a foreground ROM in upper ROM slot 0.
; The jumpblock carries the documented addresses of the entries implemented
; so far; the rest return immediately.

        .module cpcfw
        .area   _ROM (ABS)

; ---- RAM used by the firmware (&B800-&BAFF and &BE00-&BEFF) ---------------
cur_x           = 0xB800        ; text cursor, physical column (signed)
cur_y           = 0xB801        ; text cursor, physical row (signed)
ga_config       = 0xB802        ; last mode/ROM byte written to the gate array
ga_saved        = 0xB803        ; ROM state saved around screen reads
time            = 0xB804        ; 32-bit count of 300 Hz interrupts
key_prev        = 0xB810        ; 10 matrix columns, previous scan (active low)
key_now         = 0xB820        ; 10 matrix columns, current scan
key_pend        = 0xB82A        ; key index seen going down, 0xFF if none
key_pend_time   = 0xB82B        ; low byte of the tick count when it was seen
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
kb_div          = 0xB855        ; 300 Hz -> 50 Hz keyboard scan divider
snd_mixer       = 0xB856        ; copy of sound chip register 7
txt_pen         = 0xB860        ; text pen and paper (0..15, masked by mode)
txt_paper       = 0xB861
txt_mask        = 0xB862        ; pen byte XOR paper byte
txt_fill        = 0xB863        ; paper byte: every pixel in the paper ink
win_l           = 0xB864        ; text window, physical columns and rows
win_r           = 0xB865
win_t           = 0xB866
win_b           = 0xB867
scr_mode        = 0xB868        ; 0, 1 or 2
scr_bpc         = 0xB869        ; bytes per character cell line: 4, 2, 1
scr_cols        = 0xB86A        ; 20, 40, 80
win_lbyte       = 0xB86B        ; window: first byte in a pixel line
win_wbytes      = 0xB86C        ; window: bytes per pixel line
cur_flags       = 0xB86D        ; bit 0: TXT CUR OFF, bit 1: TXT CUR DISABLE
cur_shown       = 0xB86E        ; 1 while the cursor blob is on the screen
cur_addr        = 0xB86F        ; 2: cell address of the blob
cur_xor         = 0xB871        ; byte the blob was drawn with
ctl_code        = 0xB872        ; control code waiting for parameters
ctl_need        = 0xB873        ; parameters still to come
ctl_n           = 0xB874        ; parameters received
ctl_buf         = 0xB875        ; 9 bytes
snd_ch          = 0xB880        ; 3 channel blocks of CH_SIZE bytes
aenv_tab        = 0xB958        ; 15 amplitude envelopes x 16 bytes
tenv_tab        = 0xBE00        ; 15 tone envelopes x 16 bytes
JUMPBLOCK       = 0xBB00        ; 256 three-byte entries up to 0xBDFF

; channel block layout (IX offsets)
C_ACT   = 0                     ; 1 while a sound plays
C_DUR   = 1                     ; 2: >0 ticks left, 0 until the envelope ends,
                                ;    <0 envelope repeats left (negated)
C_VOL   = 3
C_VOL0  = 4
C_PER   = 5                     ; 2
C_PER0  = 7                     ; 2
C_AENV  = 9                     ; 2: amplitude envelope (its section count)
C_ASEC  = 11                    ; sections left
C_APTR  = 12                    ; 2: next section
C_ASTEP = 14                    ; steps left in the section
C_ASIZE = 15
C_APAUS = 16
C_ATIME = 17                    ; ticks left in this step
C_ADONE = 18
C_TENV  = 19                    ; 2
C_TSEC  = 21
C_TPTR  = 22                    ; 2
C_TSTEP = 24
C_TSIZE = 25
C_TPAUS = 26
C_TTIME = 27
C_TDONE = 28
C_QN    = 29                    ; sounds waiting in the queue
C_QH    = 30                    ; queue head 0..3
C_NUM   = 31                    ; channel 0..2
C_BIT   = 32                    ; channel bit 1, 2, 4
C_Q     = 33                    ; 4 queued sound blocks x 9 bytes
CH_SIZE = 72
QLEN    = 4

; ---- documented jumpblock entries implemented here -------------------------
KM_WAIT_CHAR    = 0xBB06
KM_READ_CHAR    = 0xBB09
KM_TEST_KEY     = 0xBB1E
TXT_OUTPUT      = 0xBB5A
TXT_WR_CHAR     = 0xBB5D
TXT_WIN_ENABLE  = 0xBB66
TXT_GET_WINDOW  = 0xBB69
TXT_CLEAR_WIN   = 0xBB6C
TXT_SET_COLUMN  = 0xBB6F
TXT_SET_ROW     = 0xBB72
TXT_SET_CURSOR  = 0xBB75
TXT_GET_CURSOR  = 0xBB78
TXT_CUR_ENABLE  = 0xBB7B
TXT_CUR_DISABLE = 0xBB7E
TXT_CUR_ON      = 0xBB81
TXT_CUR_OFF     = 0xBB84
TXT_PLACE_CUR   = 0xBB8A
TXT_REMOVE_CUR  = 0xBB8D
TXT_SET_PEN     = 0xBB90
TXT_GET_PEN     = 0xBB93
TXT_SET_PAPER   = 0xBB96
TXT_GET_PAPER   = 0xBB99
GRA_MOVE_ABS    = 0xBBC0
GRA_MOVE_REL    = 0xBBC3
GRA_ASK_CURSOR  = 0xBBC6
GRA_SET_PEN     = 0xBBDE
GRA_GET_PEN     = 0xBBE1
GRA_PLOT_ABS    = 0xBBEA
GRA_PLOT_REL    = 0xBBED
GRA_TEST_ABS    = 0xBBF0
GRA_TEST_REL    = 0xBBF3
GRA_LINE_ABS    = 0xBBF6
GRA_LINE_REL    = 0xBBF9
SCR_SET_MODE    = 0xBC0E
SCR_GET_MODE    = 0xBC11
SCR_SET_INK     = 0xBC32
SCR_SET_BORDER  = 0xBC38
SOUND_RESET     = 0xBCA7
SOUND_QUEUE     = 0xBCAA
SOUND_CHECK     = 0xBCAD
SOUND_RELEASE   = 0xBCB3
SOUND_AMPL_ENV  = 0xBCBC
SOUND_TONE_ENV  = 0xBCBF
SOUND_A_ADDRESS = 0xBCC2
SOUND_T_ADDRESS = 0xBCC5
KL_TIME_PLEASE  = 0xBD0D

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
        push    bc
        push    de
        ld      hl, #kb_div     ; every sixth tick (50 Hz): scan the keyboard
        dec     (hl)
        jr      nz, irq_sound
        ld      (hl), #6
        call    scan_raw
irq_sound:
        ld      hl, #snd_div    ; every third tick (100 Hz): the sound queues
        dec     (hl)
        jr      nz, irq_out
        ld      (hl), #3
        push    ix
        call    sound_tick
        pop     ix
irq_out:
        pop     de
        pop     bc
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
        ld      hl, #0xB800     ; firmware RAM to zero
        ld      de, #0xB801
        ld      bc, #0x02FF
        ld      (hl), #0
        ldir
        ld      hl, #tenv_tab
        ld      de, #tenv_tab + 1
        ld      bc, #0x00FF
        ld      (hl), #0
        ldir
        ld      a, #1
        ld      (gra_pen), a
        ld      (txt_pen), a    ; text: pen 1 on paper 0
        ld      (cur_flags), a  ; cursor blob off until TXT CUR ON
        ld      (scr_mode), a
        ld      a, #6
        ld      (kb_div), a
        call    mode_params
        call    win_full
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
        call    clear_window
        ld      hl, #key_prev
        ld      b, #10          ; nothing pressed
init_keys:
        ld      (hl), #0xFF
        inc     hl
        djnz    init_keys
        ld      hl, #key_now
        ld      b, #10
init_now:
        ld      (hl), #0xFF
        inc     hl
        djnz    init_now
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
        cp      #0xFC           ; ESC: nothing to break here
        jr      z, main_loop
        cp      #0x7F           ; DEL: back, blank, back
        jr      nz, ml_char
        ld      a, #8
        call    TXT_OUTPUT
        ld      a, #' '
        call    TXT_OUTPUT
        ld      a, #8
ml_char:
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
        .dw     KM_TEST_KEY, km_test_key
        .dw     TXT_OUTPUT, txt_output
        .dw     TXT_WR_CHAR, txt_wr_char
        .dw     TXT_WIN_ENABLE, txt_win_enable
        .dw     TXT_GET_WINDOW, txt_get_window
        .dw     TXT_CLEAR_WIN, txt_clear_window
        .dw     TXT_SET_COLUMN, txt_set_column
        .dw     TXT_SET_ROW, txt_set_row
        .dw     TXT_SET_CURSOR, txt_set_cursor
        .dw     TXT_GET_CURSOR, txt_get_cursor
        .dw     TXT_CUR_ENABLE, txt_cur_enable
        .dw     TXT_CUR_DISABLE, txt_cur_disable
        .dw     TXT_CUR_ON, txt_cur_on
        .dw     TXT_CUR_OFF, txt_cur_off
        .dw     TXT_PLACE_CUR, txt_place_cursor
        .dw     TXT_REMOVE_CUR, txt_remove_cursor
        .dw     TXT_SET_PEN, txt_set_pen
        .dw     TXT_GET_PEN, txt_get_pen
        .dw     TXT_SET_PAPER, txt_set_paper
        .dw     TXT_GET_PAPER, txt_get_paper
        .dw     SCR_SET_MODE, scr_set_mode
        .dw     SCR_GET_MODE, scr_get_mode
        .dw     SCR_SET_INK, scr_set_ink
        .dw     SCR_SET_BORDER, scr_set_border
        .dw     GRA_MOVE_ABS, gra_move_abs
        .dw     GRA_MOVE_REL, gra_move_rel
        .dw     GRA_ASK_CURSOR, gra_ask_cursor
        .dw     GRA_SET_PEN, gra_set_pen
        .dw     GRA_GET_PEN, gra_get_pen
        .dw     GRA_PLOT_ABS, gra_plot_abs
        .dw     GRA_PLOT_REL, gra_plot_rel
        .dw     GRA_TEST_ABS, gra_test_abs
        .dw     GRA_TEST_REL, gra_test_rel
        .dw     GRA_LINE_ABS, gra_line_abs
        .dw     GRA_LINE_REL, gra_line_rel
        .dw     KL_TIME_PLEASE, kl_time_please
        .dw     SOUND_RESET, sound_reset
        .dw     SOUND_QUEUE, sound_queue
        .dw     SOUND_CHECK, sound_check
        .dw     SOUND_RELEASE, sound_release
        .dw     SOUND_AMPL_ENV, sound_ampl_env
        .dw     SOUND_TONE_ENV, sound_tone_env
        .dw     SOUND_A_ADDRESS, sound_a_address
        .dw     SOUND_T_ADDRESS, sound_t_address
        .dw     0
unimplemented:
        ret

; ---- keyboard ----------------------------------------------------------------
; Read all 10 matrix columns into key_now (bit = 0 means pressed). scan_raw
; leaves the interrupt state alone (the interrupt handler calls it every
; 1/50 s); scan_matrix runs it with interrupts off, since the interrupt also
; drives the sound chip. Both keep D.
scan_matrix:
        di
        call    scan_raw
        ei
        ret
scan_raw:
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
; last call; carry clear if none. A key is reported once it has stayed down
; across a 300 Hz tick, and Shift is read at that moment, so a modifier that
; shows up a scan later still applies. ESC reads as &FC, as documented.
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
        ld      a, (de)         ; read once: the interrupt rescans key_now
        ld      b, (hl)
        ld      (hl), a
        cpl
        and     b               ; bits that were up and are now down
        ld      b, a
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
; key is down, and C = &20 while Shift is held (B is preserved). The state is
; that of the last keyboard scan, which the interrupt makes every 1/50 s, so
; this is cheap enough to poll (ESC, key 66, for a break).
km_test_key:
        push    hl
        call    key_is_down
        ld      h, a
        ld      a, (key_now + SHIFT_COL)
        cpl
        and     #(1 << SHIFT_BIT)
        ld      c, a
        ld      a, h
        or      a
        pop     hl
        ret

; KM WAIT CHAR: wait for a character, return it in A.
km_wait_char:
        call    km_read_char
        jr      nc, km_wait_char
        ret

; ---- screen mode -------------------------------------------------------------
; Mode 0: 160 x 200, 16 pens, 2 pixels a byte, 20 text columns.
; Mode 1: 320 x 200,  4 pens, 4 pixels a byte, 40 text columns.
; Mode 2: 640 x 200,  2 pens, 8 pixels a byte, 80 text columns.
; Screen byte of character row r, pixel line l, byte b:
;   &C000 + l * &800 + r * 80 + b.
mode_params:                    ; scr_bpc and scr_cols from scr_mode
        ld      a, (scr_mode)
        ld      b, a
        ld      a, #4
        ld      c, #20
        inc     b
mp_loop:
        dec     b
        jr      z, mp_done
        srl     a
        sla     c
        jr      mp_loop
mp_done:
        ld      (scr_bpc), a
        ld      a, c
        ld      (scr_cols), a
        ret

; SCR SET MODE: A = 0, 1 or 2. Clears the screen in the text paper, resets the
; text window to the whole screen and homes the cursor. Pens keep their
; numbers, masked to the new mode when drawn.
scr_set_mode:
        push    af
        push    bc
        push    de
        push    hl
        and     #3
        cp      #3
        jr      z, ssm_out
        call    cur_hide
        ld      (scr_mode), a
        ld      b, a
        ld      a, (ga_config)  ; keep the ROM enables
        and     #0xFC
        or      b
        call    set_config
        call    mode_params
        call    txt_colours
        call    win_full
        call    clear_window
        call    cur_show
ssm_out:
        pop     hl
        pop     de
        pop     bc
        pop     af
        ret

; SCR GET MODE: A = mode; carry set in mode 0, Z set in mode 1.
scr_get_mode:
        ld      a, (scr_mode)
        cp      #1
        ret

; A = pen -> screen byte with every pixel in that pen in the current mode.
; Only the bits of the pen that the mode has count. Keeps BC, DE, HL.
pen_byte:
        push    bc
        push    hl
        ld      c, a
        ld      a, (scr_mode)
        ld      hl, #pen_bits_m0
        or      a
        jr      z, pb_go
        ld      hl, #pen_bits_m1
        dec     a
        jr      z, pb_go
        ld      hl, #pen_bits_m2
pb_go:
        ld      b, #4
        xor     a
pb_loop:
        rrc     c
        jr      nc, pb_next
        or      (hl)
pb_next:
        inc     hl
        djnz    pb_loop
        pop     hl
        pop     bc
        ret
; the screen bits a pen bit 0, 1, 2, 3 sets in every pixel of a byte
pen_bits_m0:    .db     0xC0, 0x0C, 0x30, 0x03
pen_bits_m1:    .db     0xF0, 0x0F, 0x00, 0x00
pen_bits_m2:    .db     0xFF, 0x00, 0x00, 0x00

; ---- text ------------------------------------------------------------------
; The cursor is kept in physical coordinates (column, row from 0) and may lie
; outside the window: as documented, it is brought back in ("validated") just
; before a character is written, wrapping at the right edge and scrolling
; the window at the bottom. So a character in the last column leaves the
; cursor one past it, and the following CR LF does not give an empty line.

; TXT OUTPUT: print A, obeying the control codes &00-&1F (their parameters
; are collected from the following calls). Implemented: 1 (print the next
; byte as a symbol), 2/3 (cursor disable/enable), 4 (mode), 7 (bell:
; ignored), 8/9/10/11 (cursor left/right/down/up), 12 (clear window), 13
; (return), 14 (paper), 15 (pen), 16 (blank the character at the cursor),
; 30 (home), 31 (move to column, row). Other codes are consumed with their
; parameters and ignored.
txt_output:
        push    af
        push    bc
        push    de
        push    hl
        call    cur_hide
        call    out_char
        call    cur_show
txt_pop:
        pop     hl
        pop     de
        pop     bc
        pop     af
        ret

out_char:
        ld      c, a
        ld      a, (ctl_need)
        or      a
        jr      nz, oc_param
        ld      a, c
        cp      #0x20
        jr      c, oc_control
oc_print:                       ; C = character
        push    bc
        call    validate
        pop     bc
        ld      a, c
        call    draw_char
        ld      hl, #cur_x
        inc     (hl)
        ret
oc_control:
        ld      e, a
        ld      d, #0
        ld      hl, #ctl_params
        add     hl, de
        ld      a, (hl)
        or      a
        jr      z, oc_exec
        ld      (ctl_need), a
        ld      a, c
        ld      (ctl_code), a
        xor     a
        ld      (ctl_n), a
        ret
oc_param:
        ld      a, (ctl_n)
        ld      e, a
        ld      d, #0
        ld      hl, #ctl_buf
        add     hl, de
        ld      (hl), c
        inc     a
        ld      (ctl_n), a
        ld      hl, #ctl_need
        dec     (hl)
        ret     nz
        ld      a, (ctl_code)
        ld      c, a
oc_exec:                        ; C = control code, parameters in ctl_buf
        ld      a, c
        add     a, a
        ld      e, a
        ld      d, #0
        ld      hl, #ctl_jump
        add     hl, de
        ld      a, (hl)
        inc     hl
        ld      h, (hl)
        ld      l, a
        ld      a, (ctl_buf)    ; first parameter, for those that take one
        jp      (hl)

; parameter counts of the control codes &00-&1F, as documented
ctl_params:
        .db     0, 1, 0, 0, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1
        .db     0, 0, 0, 0, 0, 0, 1, 1, 0, 9, 4, 0, 3, 2, 0, 2
ctl_jump:
        .dw     cc_none, cc_symbol, cc_disable, cc_enable, cc_mode, cc_none, cc_none, cc_none
        .dw     cc_left, cc_right, cc_down, cc_up, cc_clear, cc_return, cc_paper, cc_pen
        .dw     cc_blank, cc_none, cc_none, cc_none, cc_none, cc_none, cc_none, cc_none
        .dw     cc_none, cc_none, cc_none, cc_none, cc_none, cc_none, cc_home, cc_locate

cc_none:
        ret
cc_symbol:
        ld      c, a
        jp      oc_print
cc_disable:
        ld      hl, #cur_flags
        set     1, (hl)
        ret
cc_enable:
        ld      hl, #cur_flags
        res     1, (hl)
        ret
cc_mode:
        jp      scr_set_mode
cc_paper:
        jp      txt_set_paper
cc_pen:
        jp      txt_set_pen
cc_left:
        ld      hl, #cur_x
        dec     (hl)
        ret
cc_right:
        ld      hl, #cur_x
        inc     (hl)
        ret
cc_down:
        ld      hl, #cur_y
        inc     (hl)
        jp      fix_y
cc_up:
        ld      hl, #cur_y
        dec     (hl)
        jp      fix_y
cc_return:
        ld      a, (win_l)
        ld      (cur_x), a
        ret
cc_clear:
        jp      clear_window
cc_blank:
        call    validate
        ld      a, #' '
        jp      draw_char
cc_home:
        ld      a, (win_l)
        ld      (cur_x), a
        ld      a, (win_t)
        ld      (cur_y), a
        ret
cc_locate:                      ; column, row from 1 within the window
        ld      hl, #win_l
        dec     a
        add     a, (hl)
        ld      (cur_x), a
        ld      a, (ctl_buf + 1)
        ld      hl, #win_t
        dec     a
        add     a, (hl)
        ld      (cur_y), a
        ret

; Bring the cursor into the window: past the right edge -> start of the next
; line, before the left edge -> end of the previous one; below the bottom
; -> scroll the window up, above the top -> scroll it down.
validate:
        push    bc
        ld      a, (win_r)
        add     a, #0x80
        ld      b, a
        ld      a, (cur_x)
        add     a, #0x80        ; signed compare as unsigned with 0x80 added
        cp      b
        jr      z, va_left
        jr      c, va_left
        ld      a, (win_l)      ; x > right
        ld      (cur_x), a
        ld      hl, #cur_y
        inc     (hl)
        jr      va_y
va_left:
        ld      a, (win_l)
        add     a, #0x80
        ld      b, a
        ld      a, (cur_x)
        add     a, #0x80
        cp      b
        jr      nc, va_y
        ld      a, (win_r)      ; x < left
        ld      (cur_x), a
        ld      hl, #cur_y
        dec     (hl)
va_y:
        pop     bc
fix_y:                          ; the row alone (line feed, cursor up)
        push    bc
        ld      a, (win_b)
        add     a, #0x80
        ld      b, a
        ld      a, (cur_y)
        add     a, #0x80
        cp      b
        jr      z, fy_top
        jr      c, fy_top
        ld      a, (win_b)      ; below the window: scroll up one line
        ld      (cur_y), a
        pop     bc
        jp      scroll_up
fy_top:
        ld      a, (win_t)
        add     a, #0x80
        ld      b, a
        ld      a, (cur_y)
        add     a, #0x80
        cp      b
        pop     bc
        ret     nc
        ld      a, (win_t)      ; above the window: scroll down one line
        ld      (cur_y), a
        jp      scroll_down

; TXT WR CHAR: draw A at the cursor without obeying control codes.
txt_wr_char:
        push    af
        push    bc
        push    de
        push    hl
        call    cur_hide
        ld      c, a
        call    oc_print
        call    cur_show
        jp      txt_pop

; TXT CLEAR WINDOW: clear the window in the paper and home the cursor.
txt_clear_window:
        push    af
        push    bc
        push    de
        push    hl
        call    cur_hide
        call    clear_window
        call    cur_show
        jp      txt_pop

; TXT WIN ENABLE: H, D = edge columns, L, E = edge rows (physical, from 0,
; either order). Clipped to the screen; the cursor goes to the top left.
txt_win_enable:
        push    af
        push    bc
        push    de
        push    hl
        call    cur_hide
        ld      a, h            ; H = left, D = right
        cp      d
        jr      c, twe_cols
        ld      h, d
        ld      d, a
twe_cols:
        ld      a, l            ; L = top, E = bottom
        cp      e
        jr      c, twe_rows
        ld      l, e
        ld      e, a
twe_rows:
        ld      a, (scr_cols)
        dec     a
        ld      b, a
        ld      a, d
        call    clamp_b
        ld      (win_r), a
        ld      a, h
        call    clamp_b
        ld      (win_l), a
        ld      b, #24
        ld      a, e
        call    clamp_b
        ld      (win_b), a
        ld      a, l
        call    clamp_b
        ld      (win_t), a
        call    win_derive
        call    cc_home
        call    cur_show
        jp      txt_pop
clamp_b:                        ; A = min(A, B)
        cp      b
        ret     c
        ld      a, b
        ret

; TXT GET WINDOW: H, L = left column, top row; D, E = right column, bottom
; row (physical). Carry clear if the window is the whole screen.
txt_get_window:
        ld      a, (win_l)
        ld      h, a
        ld      a, (win_t)
        ld      l, a
        ld      a, (win_r)
        ld      d, a
        ld      a, (win_b)
        ld      e, a
        cp      #24             ; bottom 24, top and left 0: whole screen
        jr      nz, tgw_part
        ld      a, h
        or      l
        jr      nz, tgw_part
        ld      a, (scr_cols)
        dec     a
        cp      d
        jr      nz, tgw_part
        or      a
        ret
tgw_part:
        scf
        ret

; Window = whole screen.
win_full:
        xor     a
        ld      (win_l), a
        ld      (win_t), a
        ld      a, #24
        ld      (win_b), a
        ld      a, (scr_cols)
        dec     a
        ld      (win_r), a
        ; fall through
; win_lbyte, win_wbytes from the window and the mode
win_derive:
        push    bc
        ld      a, (win_l)
        call    times_bpc
        ld      (win_lbyte), a
        ld      a, (win_l)
        ld      b, a
        ld      a, (win_r)
        sub     b
        inc     a
        call    times_bpc
        ld      (win_wbytes), a
        pop     bc
        ret
times_bpc:                      ; A = A * bytes per character (A * bpc <= 80)
        push    bc
        ld      c, a
        ld      a, (scr_bpc)
        ld      b, a
        ld      a, c
tb_loop:
        srl     b
        jr      z, tb_done
        add     a, a
        jr      tb_loop
tb_done:
        pop     bc
        ret

; TXT SET CURSOR: H = column, L = row, both from 1 within the window.
txt_set_cursor:
        push    af
        push    bc
        push    de
        push    hl
        call    cur_hide
        ld      a, l
        ld      (ctl_buf + 1), a
        ld      a, h
        call    cc_locate
        call    cur_show
        jp      txt_pop
; TXT SET COLUMN: A = column from 1. TXT SET ROW: A = row from 1.
txt_set_column:
        push    af
        push    bc
        push    de
        push    hl
        call    cur_hide
        ld      hl, #win_l
        dec     a
        add     a, (hl)
        ld      (cur_x), a
        call    cur_show
        jp      txt_pop
txt_set_row:
        push    af
        push    bc
        push    de
        push    hl
        call    cur_hide
        ld      hl, #win_t
        dec     a
        add     a, (hl)
        ld      (cur_y), a
        call    cur_show
        jp      txt_pop

; TXT GET CURSOR: H = column, L = row, both from 1 within the window.
txt_get_cursor:
        push    af
        push    bc
        ld      a, (win_l)
        ld      b, a
        ld      a, (cur_x)
        sub     b
        inc     a
        ld      h, a
        ld      a, (win_t)
        ld      b, a
        ld      a, (cur_y)
        sub     b
        inc     a
        ld      l, a
        pop     bc
        pop     af
        ret

; ---- cursor blob ------------------------------------------------------------
; Shown (the character cell inverted between pen and paper) while neither
; TXT CUR OFF nor TXT CUR DISABLE is in force; every routine that writes to
; the text screen takes it away first and puts it back after.
txt_cur_on:
        push    hl
        ld      hl, #cur_flags
        res     0, (hl)
        jr      tco_show
txt_cur_enable:
        push    hl
        ld      hl, #cur_flags
        res     1, (hl)
tco_show:
        pop     hl
        jr      cur_show
txt_cur_off:
        call    cur_hide
        push    hl
        ld      hl, #cur_flags
        set     0, (hl)
        pop     hl
        ret
txt_cur_disable:
        call    cur_hide
        push    hl
        ld      hl, #cur_flags
        set     1, (hl)
        pop     hl
        ret
; TXT PLACE CURSOR / TXT REMOVE CURSOR: put the blob up or take it away
; whatever the enables say.
txt_place_cursor:
        push    af
        ld      a, (cur_flags)
        push    af
        xor     a
        ld      (cur_flags), a
        call    cur_show
        pop     af
        ld      (cur_flags), a
        pop     af
        ret
txt_remove_cursor:
        jr      cur_hide

cur_show:
        push    af
        ld      a, (cur_flags)
        or      a
        jr      nz, cs_out
        ld      a, (cur_shown)
        or      a
        jr      nz, cs_out
        push    bc
        push    de
        push    hl
        ld      a, (cur_x)      ; the cell the cursor stands for, clipped
        ld      b, a            ; into the window
        ld      a, (win_l)
        ld      c, a
        ld      a, (win_r)
        call    clip_signed
        ld      d, a            ; column
        ld      a, (cur_y)
        ld      b, a
        ld      a, (win_t)
        ld      c, a
        ld      a, (win_b)
        call    clip_signed
        ld      e, a            ; row
        call    cell_addr_de
        ld      (cur_addr), hl
        ld      a, (txt_mask)
        or      a
        jr      nz, cs_mask
        dec     a               ; pen = paper: invert every bit
cs_mask:
        ld      (cur_xor), a
        call    cur_xor_cell
        ld      a, #1
        ld      (cur_shown), a
        pop     hl
        pop     de
        pop     bc
cs_out:
        pop     af
        ret
cur_hide:
        push    af
        ld      a, (cur_shown)
        or      a
        jr      z, ch_out
        xor     a
        ld      (cur_shown), a
        push    bc
        push    de
        push    hl
        ld      hl, (cur_addr)
        call    cur_xor_cell
        pop     hl
        pop     de
        pop     bc
ch_out:
        pop     af
        ret
; B = value, C = low, A = high (all signed small) -> A = B clipped
clip_signed:
        add     a, #0x80
        ld      e, a
        ld      a, b
        add     a, #0x80
        cp      e
        jr      c, clp_lo
        ld      a, e
clp_lo:
        ld      b, a
        ld      a, c
        add     a, #0x80
        cp      b
        jr      nc, clp_out
        ld      a, b
clp_out:
        sub     #0x80
        ret
cur_xor_cell:                   ; HL = cell; XOR every byte with cur_xor
        call    rom_off
        ld      c, #8
cx_line:
        push    hl
        ld      a, (scr_bpc)
        ld      b, a
cx_byte:
        ld      a, (cur_xor)
        xor     (hl)
        ld      (hl), a
        inc     hl
        djnz    cx_byte
        pop     hl
        ld      a, h
        add     a, #0x08
        ld      h, a
        dec     c
        jr      nz, cx_line
        jp      rom_restore

; HL = screen address of the cell at column D, row E (pixel line 0).
cell_addr_de:
        ld      l, e
        ld      h, #0
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        push    bc
        ld      b, h
        ld      c, l
        add     hl, hl
        add     hl, hl
        add     hl, bc          ; row * 80
        ld      a, d
        call    times_bpc
        ld      c, a
        ld      b, #0xC0
        add     hl, bc
        pop     bc
        ret

; Draw character A at the (validated) cursor in the text pen on the paper.
; Each screen byte is paper ^ ((pen ^ paper) & pixels), with pen ^ paper in C
; and the paper byte in B. A cell's 8 pixel lines are &800 apart; the last
; step carries out of &FFxx, which ends the loop.
draw_char:
        ld      l, a
        ld      h, #0
        add     hl, hl
        add     hl, hl
        add     hl, hl
        ld      de, #font
        add     hl, de
        push    hl              ; glyph
        ld      a, (cur_x)
        ld      d, a
        ld      a, (cur_y)
        ld      e, a
        call    cell_addr_de
        pop     de              ; DE = glyph, HL = screen
        ld      a, (txt_mask)
        ld      c, a
        ld      a, (txt_fill)
        ld      b, a
        ld      a, (scr_mode)
        or      a
        jr      z, dc_m0
        dec     a
        jr      z, dc_m1
dc_m2:                          ; mode 2: one byte, a bit per pixel
        ld      a, (de)
        and     c
        xor     b
        ld      (hl), a
        inc     de
        ld      a, h
        add     a, #0x08
        ld      h, a
        jr      nc, dc_m2
        ret
dc_m1:                          ; mode 1: two bytes of four pixels, each
        ld      a, (de)         ; pixel's bit in both nibbles
        push    de
        ld      e, a
        and     #0xF0
        ld      d, a
        rrca
        rrca
        rrca
        rrca
        or      d
        and     c
        xor     b
        ld      (hl), a
        inc     hl
        ld      a, e
        and     #0x0F
        ld      d, a
        rlca
        rlca
        rlca
        rlca
        or      d
        and     c
        xor     b
        ld      (hl), a
        dec     hl
        pop     de
        inc     de
        ld      a, h
        add     a, #0x08
        ld      h, a
        jr      nc, dc_m1
        ret
dc_m0:                          ; mode 0: four bytes of two pixels, the left
        ld      a, (de)         ; one in bits 7, 5, 3, 1, the right one in
        push    de              ; bits 6, 4, 2, 0
        push    hl
        ld      e, a
        ld      d, #4
dc_m0b:
        xor     a
        sla     e
        jr      nc, dc_m0r
        or      #0xAA
dc_m0r:
        sla     e
        jr      nc, dc_m0c
        or      #0x55
dc_m0c:
        and     c
        xor     b
        ld      (hl), a
        inc     hl
        dec     d
        jr      nz, dc_m0b
        pop     hl
        pop     de
        inc     de
        ld      a, h
        add     a, #0x08
        ld      h, a
        jr      nc, dc_m0
        ret

; TXT SET PEN: A = pen. TXT SET PAPER: A = paper. Pens 0..15; a mode uses
; the low bits it has (0..1 in mode 2, 0..3 in mode 1).
txt_set_pen:
        push    af
        push    bc
        and     #15
        call    cur_hide
        ld      (txt_pen), a
        jr      txt_set_done
txt_set_paper:
        push    af
        push    bc
        and     #15
        call    cur_hide
        ld      (txt_paper), a
txt_set_done:
        call    txt_colours
        call    cur_show
        pop     bc
        pop     af
        ret
txt_get_pen:
        ld      a, (txt_pen)
        ret
txt_get_paper:
        ld      a, (txt_paper)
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

; Clear the window in the paper and home the cursor.
clear_window:
        ld      a, (win_t)
        ld      d, a
        ld      a, (win_b)
        ld      e, a
        call    clear_rows
        jp      cc_home

; Fill window rows D..E with the paper (LDIR reads back what it writes, so
; the upper ROM is switched out meanwhile).
clear_rows:
        call    rom_off
        ld      a, d
cr_row:
        push    af
        push    de
        call    row_base
        ld      a, #8
cr_line:
        push    af
        push    hl
        ld      a, (txt_fill)
        ld      (hl), a
        ld      a, (win_wbytes)
        dec     a
        jr      z, cr_one
        ld      c, a
        ld      b, #0
        ld      d, h
        ld      e, l
        inc     de
        ldir
cr_one:
        pop     hl
        ld      a, h
        add     a, #0x08
        ld      h, a
        pop     af
        dec     a
        jr      nz, cr_line
        pop     de
        pop     af
        cp      e
        jr      z, cr_done
        inc     a
        jr      cr_row
cr_done:
        jp      rom_restore

; A = row -> HL = &C000 + row * 80 + win_lbyte. Keeps BC, DE.
row_base:
        push    de
        ld      l, a
        ld      h, #0
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        ld      d, h
        ld      e, l
        add     hl, hl
        add     hl, hl
        add     hl, de
        ld      a, (win_lbyte)
        ld      e, a
        ld      d, #0xC0
        add     hl, de
        pop     de
        ret

; Scroll the window up one line; the new bottom line is in the paper.
scroll_up:
        call    rom_off         ; screen reads must not see the upper ROM
        ld      a, (win_t)
su_row:
        ld      c, a
        ld      a, (win_b)
        cp      c
        jr      z, su_last
        ld      a, c
        push    bc
        call    row_base
        ld      de, #80
        call    move_row        ; row + 1 -> row
        pop     bc
        ld      a, c
        inc     a
        jr      su_row
su_last:
        call    rom_restore
        ld      d, c
        ld      e, c
        jp      clear_rows
; Scroll the window down one line; the new top line is in the paper.
scroll_down:
        call    rom_off
        ld      a, (win_b)
sd_row:
        ld      c, a
        ld      a, (win_t)
        cp      c
        jr      z, su_last
        ld      a, c
        push    bc
        call    row_base
        ld      de, #-80
        call    move_row        ; row - 1 -> row
        pop     bc
        ld      a, c
        dec     a
        jr      sd_row
; Copy the window part of the row at HL + DE to the row at HL, all 8 lines.
move_row:
        ld      b, #8
mr_line:
        push    bc
        push    hl
        push    de
        ex      de, hl
        add     hl, de          ; HL = source, DE = destination
        ld      a, (win_wbytes)
        ld      c, a
        ld      b, #0
        ldir
        pop     de
        pop     hl
        ld      a, h
        add     a, #0x08
        ld      h, a
        pop     bc
        djnz    mr_line
        ret

print_str:
        ld      a, (hl)
        or      a
        ret     z
        call    txt_output
        inc     hl
        jr      print_str

; ---- inks -------------------------------------------------------------------
; SCR SET INK: A = ink, B = firmware colour (C, the flash colour, is ignored).
scr_set_ink:
        push    af
        push    bc
        push    hl
        and     #15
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
; Each channel (A, B, C) plays one sound and keeps up to four more waiting.
; The interrupt runs the queues 100 times a second: it counts durations down,
; steps the amplitude and tone envelopes and starts the next sound when one
; ends. Sound blocks, envelopes and the SOUND CHECK status follow the
; published firmware interface:
;   sound block: channels and flags (bits 0-2 A/B/C, bits 3-5 rendezvous
;     (ignored here), bit 6 hold, bit 7 flush), amplitude envelope, tone
;     envelope, tone period (2), noise period, start volume, duration (2):
;     >0 in 1/100 s, 0 = as long as the amplitude envelope, <0 = the
;     amplitude envelope repeated that many times.
;   amplitude envelope: section count, then up to 5 sections of (step count,
;     step size, pause time in 1/100 s, 0 = 256); a step count of 0 sets the
;     volume to the step size. Envelope 0 is "constant volume for 2 s".
;     Hardware envelope sections are not supported (skipped).
;   tone envelope: section count (bit 7: repeat), then up to 5 sections of
;     (step count, step size, pause time); a step count of &F0 + n sets the
;     period to n * 256 + step size.
; Write A to sound chip register C (through PPI port A, control on port C).
psg_write::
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
        ld      a, #3
        ld      (snd_div), a
        ld      ix, #snd_ch
        ld      b, #0
si_ch:
        ld      C_NUM(ix), b
        ld      a, b
        inc     a
        cp      #3
        jr      nz, si_bit
        inc     a               ; channel bits 1, 2, 4
si_bit:
        ld      C_BIT(ix), a
        ld      de, #CH_SIZE
        add     ix, de
        inc     b
        ld      a, b
        cp      #3
        jr      nz, si_ch
        ; fall through
; Silence every channel and empty the queues. Interrupts must be off (or not
; yet on).
snd_silence:
        ld      a, #0x3F        ; tones and noise off, I/O port A input
        ld      (snd_mixer), a
        ld      c, #7
        call    psg_write
        ld      ix, #snd_ch
        ld      b, #3
ss_ch:
        xor     a
        ld      C_QN(ix), a
        call    ch_stop
        ld      de, #CH_SIZE
        add     ix, de
        djnz    ss_ch
        ret

; SOUND RESET: stop all sounds and empty the queues.
sound_reset:
        push    bc
        push    de
        push    hl
        push    ix
        di
        call    snd_silence
        ei
        jp      snd_pop

; Channel IX: no sound now (volume 0, tone and noise off).
ch_stop:
        push    bc
        xor     a
        ld      C_ACT(ix), a
        ld      a, C_NUM(ix)
        add     a, #8
        ld      c, a
        xor     a
        call    psg_write       ; volume 0
        ld      a, C_BIT(ix)
        ld      b, a
        add     a, a
        add     a, a
        add     a, a
        or      b               ; tone bit and noise bit
        ld      hl, #snd_mixer
        or      (hl)
        ld      (hl), a
        ld      c, #7
        call    psg_write
        pop     bc
        ret

; SOUND QUEUE: HL = 9-byte sound block. Carry set if the sound was added to
; the queue of every channel it names; carry clear (nothing added) if one of
; those queues is full. A flush (bit 7) first empties the named channels.
sound_queue:
        push    bc
        push    de
        push    hl
        push    ix
        ex      de, hl          ; DE = block
        di
        ld      a, (de)
        bit     7, a
        jr      z, sq_check
        call    for_channels    ; flush
        .dw     sq_flush
sq_check:
        ld      a, (de)
        call    for_channels
        .dw     sq_full
        jr      c, sq_refused
        ld      a, (de)
        call    for_channels
        .dw     sq_add
        ei
        scf
        jr      sq_out
sq_refused:
        ei
        or      a
sq_out:
        pop     ix
        pop     hl
        pop     de
        pop     bc
        ret
sq_flush:
        xor     a
        ld      C_QN(ix), a
        jp      ch_stop
sq_full:                        ; carry set if the queue of IX is full
        ld      a, C_QN(ix)
        cp      #QLEN
        ccf
        ret
sq_add:                         ; copy the block at DE to the tail of IX's queue
        push    de
        ld      a, C_QH(ix)
        add     a, C_QN(ix)
        and     #QLEN - 1
        call    q_entry
        ex      de, hl          ; DE = slot, HL = block
        ld      bc, #9
        ldir
        inc     C_QN(ix)
        pop     de
        or      a
        ret
; A = slot -> HL = address of that queue entry of channel IX
q_entry:
        ld      l, a
        add     a, a
        add     a, a
        add     a, a
        add     a, l            ; * 9
        add     a, #C_Q
        push    ix
        pop     hl
        add     a, l
        ld      l, a
        ret     nc
        inc     h
        ret

; Call the routine whose address follows the call once for each channel
; named in bits 0-2 of A, with IX = its block; DE is passed on. Stops with
; carry set as soon as a call returns carry set. Uses BC, HL.
for_channels:
        ex      (sp), hl
        ld      c, (hl)
        inc     hl
        ld      b, (hl)
        inc     hl
        ex      (sp), hl        ; return past the address
        ld      ix, #snd_ch
        ld      h, #3
fc_loop:
        rrca
        jr      nc, fc_next
        push    af
        push    hl
        push    bc
        ld      hl, #fc_ret
        push    hl
        push    bc
        ret                     ; call (BC)
fc_ret:
        pop     bc
        pop     hl
        jr      c, fc_stop
        pop     af
fc_next:
        push    de
        ld      de, #CH_SIZE
        add     ix, de
        pop     de
        dec     h
        jr      nz, fc_loop
        or      a
        ret
fc_stop:
        pop     af
        scf
        ret

; SOUND CHECK: A = one channel bit -> A = status: bits 0-2 free places in
; the queue, bits 3-5 the rendezvous bits and bit 6 the hold bit of the
; sound waiting at its head, bit 7 set while a sound plays.
sound_check:
        push    bc
        push    de
        push    hl
        push    ix
        di
        call    ch_of_bit
        ld      a, #QLEN
        sub     C_QN(ix)
        ld      b, a
        ld      a, C_QN(ix)
        or      a
        jr      z, sc_act
        ld      a, C_QH(ix)
        call    q_entry
        ld      a, (hl)
        and     #0x78
        or      b
        ld      b, a
sc_act:
        ld      a, C_ACT(ix)
        or      a
        ld      a, b
        jr      z, sc_ret
        or      #0x80
sc_ret:
        ei
snd_pop:
        pop     ix
        pop     hl
        pop     de
        pop     bc
        ret
ch_of_bit:                      ; A = channel bit -> IX = its block (A, B or C)
        ld      ix, #snd_ch
        ld      de, #CH_SIZE
        rrca
        ret     c
        add     ix, de
        rrca
        ret     c
        add     ix, de
        ret

; SOUND RELEASE: A = channel bits; the sounds held at the head of those
; queues may start.
sound_release:
        push    bc
        push    de
        push    hl
        push    ix
        di
        call    for_channels
        .dw     sr_one
        ei
        jr      snd_pop
sr_one:
        ld      a, C_QN(ix)
        or      a
        ret     z
        ld      a, C_QH(ix)
        call    q_entry
        res     6, (hl)
        or      a
        ret

; SOUND AMPL ENVELOPE / SOUND TONE ENVELOPE: A = envelope 1..15, HL = 16-byte
; block, copied. Carry clear if the number is out of range.
sound_ampl_env:
        push    de
        push    bc
        ex      de, hl
        call    sound_a_address
        jr      env_copy
sound_tone_env:
        push    de
        push    bc
        ex      de, hl
        call    sound_t_address
env_copy:
        jr      nc, ec_out
        ex      de, hl          ; HL = block, DE = envelope
        push    hl
        ld      bc, #16
        di                      ; the interrupt may be reading it
        ldir
        ei
        pop     hl
        scf
ec_out:
        pop     bc
        pop     de
        ret
; SOUND A ADDRESS / SOUND T ADDRESS: A = envelope 1..15 -> HL = its 16 bytes,
; carry set; carry clear if out of range.
sound_a_address:
        ld      hl, #aenv_tab - 16
        jr      env_addr
sound_t_address:
        ld      hl, #tenv_tab - 16
env_addr:
        or      a
        ret     z
        cp      #16
        ret     nc
        push    de
        push    af
        ld      e, a
        ld      d, #0
        ex      de, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, hl
        add     hl, de
        pop     af
        pop     de
        scf
        ret

; Interrupt part, 100 times a second.
sound_tick:
        ld      ix, #snd_ch
        ld      b, #3
st_ch:
        push    bc
        ld      a, C_ACT(ix)
        or      a
        jr      z, st_idle
        ld      l, C_DUR(ix)    ; a duration in 1/100 s counts down
        ld      h, C_DUR + 1(ix)
        bit     7, h
        jr      nz, st_env
        ld      a, h
        or      l
        jr      z, st_env
        dec     hl
        ld      C_DUR(ix), l
        ld      C_DUR + 1(ix), h
        ld      a, h
        or      l
        jr      nz, st_env
        call    ch_stop         ; time is up
        jr      st_idle
st_env:
        ld      a, C_ADONE(ix)
        or      a
        jr      nz, st_tone
        dec     C_ATIME(ix)
        call    z, a_step
        ld      a, C_ACT(ix)
        or      a
        jr      z, st_idle
st_tone:
        ld      a, C_TDONE(ix)
        or      a
        jr      nz, st_next
        dec     C_TTIME(ix)
        call    z, t_step
        jr      st_next
st_idle:
        ld      a, C_QN(ix)     ; free: start the next sound, unless held
        or      a
        call    nz, s_start
st_next:
        ld      de, #CH_SIZE
        add     ix, de
        pop     bc
        djnz    st_ch
        ret

; Start the sound at the head of IX's queue (QN > 0) unless it is held.
s_start:
        ld      a, C_QH(ix)
        call    q_entry
        bit     6, (hl)
        ret     nz
        ld      a, C_QH(ix)
        inc     a
        and     #QLEN - 1
        ld      C_QH(ix), a
        dec     C_QN(ix)
        inc     hl
        ld      a, (hl)         ; amplitude envelope
        and     #15
        push    hl
        ld      hl, #default_aenv
        jr      z, ss_aenv
        call    sound_a_address
ss_aenv:
        ld      C_AENV(ix), l
        ld      C_AENV + 1(ix), h
        pop     hl
        inc     hl
        ld      a, (hl)         ; tone envelope
        and     #15
        push    hl
        ld      hl, #0
        jr      z, ss_tenv
        call    sound_t_address
ss_tenv:
        ld      C_TENV(ix), l
        ld      C_TENV + 1(ix), h
        pop     hl
        inc     hl
        ld      a, (hl)         ; tone period
        ld      C_PER(ix), a
        ld      C_PER0(ix), a
        ld      e, a
        inc     hl
        ld      a, (hl)
        and     #0x0F
        ld      C_PER + 1(ix), a
        ld      C_PER0 + 1(ix), a
        or      e
        ld      d, a            ; D = 0: no tone
        inc     hl
        ld      a, (hl)         ; noise period
        and     #0x1F
        ld      e, a            ; E = 0: no noise
        inc     hl
        ld      a, (hl)         ; volume
        and     #15
        ld      C_VOL(ix), a
        ld      C_VOL0(ix), a
        inc     hl
        ld      a, (hl)         ; duration
        ld      C_DUR(ix), a
        inc     hl
        ld      a, (hl)
        ld      C_DUR + 1(ix), a
        ld      a, e            ; noise period register (shared)
        or      a
        jr      z, ss_mix
        ld      c, #6
        call    psg_write
ss_mix:
        ld      hl, #snd_mixer  ; mixer: this channel's tone and noise
        ld      a, C_BIT(ix)
        ld      b, a
        add     a, a
        add     a, a
        add     a, a
        or      b
        or      (hl)
        ld      c, a            ; both off
        ld      a, d
        or      a
        jr      z, ss_notone
        ld      a, b
        cpl
        and     c
        ld      c, a
ss_notone:
        ld      a, e
        or      a
        jr      z, ss_nonoise
        ld      a, b
        add     a, a
        add     a, a
        add     a, a
        cpl
        and     c
        ld      c, a
ss_nonoise:
        ld      (hl), c
        ld      a, c
        ld      c, #7
        call    psg_write
        call    write_period
        ld      a, #1
        ld      C_ACT(ix), a
        call    a_restart
        ret     z               ; the sound already ended
        xor     a
        ld      C_TDONE(ix), a
        ld      a, C_TENV + 1(ix)
        or      a
        jp      nz, t_restart
        inc     a
        ld      C_TDONE(ix), a
        ret

; amplitude envelope 0: one section, one step of 0 lasting 2 s
default_aenv:
        .db     1, 1, 0, 200

; (Re)start the amplitude envelope from the first section and the start
; volume, and take its first step. Z set (and the sound stopped) if that
; ended the sound.
a_restart:
        ld      l, C_AENV(ix)
        ld      h, C_AENV + 1(ix)
        ld      a, (hl)
        and     #7
        cp      #6
        jr      c, ar_n
        ld      a, #5
ar_n:
        ld      C_ASEC(ix), a
        inc     hl
        ld      C_APTR(ix), l
        ld      C_APTR + 1(ix), h
        xor     a
        ld      C_ASTEP(ix), a
        ld      C_ADONE(ix), a
        ld      a, C_VOL0(ix)
        ld      C_VOL(ix), a
        ; fall through
; Next step of the amplitude envelope.
a_step:
        ld      a, C_ASTEP(ix)
        or      a
        jr      nz, as_do
as_section:
        ld      a, C_ASEC(ix)
        or      a
        jr      z, as_end
        dec     C_ASEC(ix)
        ld      l, C_APTR(ix)
        ld      h, C_APTR + 1(ix)
        ld      a, (hl)         ; step count
        inc     hl
        ld      c, (hl)         ; step size
        inc     hl
        ld      b, (hl)         ; pause
        inc     hl
        ld      C_APTR(ix), l
        ld      C_APTR + 1(ix), h
        ld      C_ASIZE(ix), c
        ld      C_APAUS(ix), b
        bit     7, a
        jr      z, as_soft
        ld      a, #1           ; hardware envelope section: not supported,
        ld      C_ATIME(ix), a  ; passed over after one tick
        or      a
        ret
as_soft:
        or      a
        jr      nz, as_steps
        ld      a, c            ; step count 0: absolute volume
        and     #15
        ld      C_VOL(ix), a
        ld      C_ATIME(ix), b
        jr      as_write
as_steps:
        ld      C_ASTEP(ix), a
as_do:
        dec     C_ASTEP(ix)
        ld      a, C_VOL(ix)
        add     a, C_ASIZE(ix)
        and     #15
        ld      C_VOL(ix), a
        ld      a, C_APAUS(ix)
        ld      C_ATIME(ix), a
as_write:
        push    bc
        ld      a, C_NUM(ix)
        add     a, #8
        ld      c, a
        ld      a, C_VOL(ix)
        call    psg_write
        pop     bc
        or      #1              ; Z clear: still playing
        ret
as_end:                         ; the envelope has run out
        ld      l, C_DUR(ix)
        ld      h, C_DUR + 1(ix)
        bit     7, h
        jr      nz, as_repeat
        ld      a, h
        or      l
        jr      z, as_stop
        ld      a, #1           ; a set duration: hold the last volume
        ld      C_ADONE(ix), a
        or      a
        ret
as_repeat:
        inc     hl
        ld      C_DUR(ix), l
        ld      C_DUR + 1(ix), h
        ld      a, h
        or      l
        jr      z, as_stop
        ld      l, C_AENV(ix)   ; an empty envelope cannot repeat
        ld      h, C_AENV + 1(ix)
        ld      a, (hl)
        and     #7
        jr      z, as_stop
        jp      a_restart
as_stop:
        call    ch_stop
        xor     a               ; Z set: ended
        ret

; (Re)start the tone envelope, from the start period.
t_restart:
        ld      l, C_TENV(ix)
        ld      h, C_TENV + 1(ix)
        ld      a, (hl)
        and     #7
        cp      #6
        jr      c, tr_n
        ld      a, #5
tr_n:
        ld      C_TSEC(ix), a
        or      a
        jr      nz, tr_go
        inc     a               ; no sections: nothing to do
        ld      C_TDONE(ix), a
        ret
tr_go:
        inc     hl
        ld      C_TPTR(ix), l
        ld      C_TPTR + 1(ix), h
        xor     a
        ld      C_TSTEP(ix), a
        ld      a, C_PER0(ix)
        ld      C_PER(ix), a
        ld      a, C_PER0 + 1(ix)
        ld      C_PER + 1(ix), a
        ; fall through
; Next step of the tone envelope.
t_step:
        ld      a, C_TSTEP(ix)
        or      a
        jr      nz, ts_do
ts_section:
        ld      a, C_TSEC(ix)
        or      a
        jr      z, ts_end
        dec     C_TSEC(ix)
        ld      l, C_TPTR(ix)
        ld      h, C_TPTR + 1(ix)
        ld      a, (hl)         ; step count
        inc     hl
        ld      c, (hl)         ; step size
        inc     hl
        ld      b, (hl)         ; pause
        inc     hl
        ld      C_TPTR(ix), l
        ld      C_TPTR + 1(ix), h
        ld      C_TSIZE(ix), c
        ld      C_TPAUS(ix), b
        cp      #0xF0
        jr      c, ts_rel
        and     #0x0F           ; absolute period
        ld      C_PER + 1(ix), a
        ld      C_PER(ix), c
        ld      C_TTIME(ix), b
        jr      write_period
ts_rel:
        or      a
        jr      nz, ts_steps
        ld      C_TTIME(ix), b  ; no steps: a pause
        ret
ts_steps:
        ld      C_TSTEP(ix), a
ts_do:
        dec     C_TSTEP(ix)
        ld      a, C_TSIZE(ix)  ; period += signed step size, 12 bits
        ld      e, a
        rlca
        sbc     a, a
        ld      d, a
        ld      l, C_PER(ix)
        ld      h, C_PER + 1(ix)
        add     hl, de
        ld      a, h
        and     #0x0F
        ld      C_PER + 1(ix), a
        ld      C_PER(ix), l
        ld      a, C_TPAUS(ix)
        ld      C_TTIME(ix), a
        ; fall through
; Tone period of channel IX to the sound chip.
write_period:
        push    bc
        ld      a, C_NUM(ix)
        add     a, a
        ld      c, a
        ld      a, C_PER(ix)
        call    psg_write
        inc     c
        ld      a, C_PER + 1(ix)
        call    psg_write
        pop     bc
        ret
ts_end:
        ld      l, C_TENV(ix)
        ld      h, C_TENV + 1(ix)
        bit     7, (hl)
        jp      nz, t_restart   ; a repeating envelope starts again
        ld      a, #1
        ld      C_TDONE(ix), a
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

; ---- graphics (user coordinates 0..639 x 0..399, origin bottom left) -------
; A user x is 4, 2 or 1 pixels' worth in mode 0, 1, 2; a user y is half a
; pixel line in every mode.
gra_move_rel:                   ; DE, HL = offsets
        push    bc
        call    gra_rel
        pop     bc
gra_move_abs:                   ; DE = x, HL = y
        ld      (gra_x), de
        ld      (gra_y), hl
        ret
gra_ask_cursor:                 ; DE = x, HL = y of the current position
        ld      de, (gra_x)
        ld      hl, (gra_y)
        ret
gra_rel:                        ; DE += x, HL += y
        push    hl
        ld      hl, (gra_x)
        add     hl, de
        ex      de, hl
        ld      hl, (gra_y)
        pop     bc
        add     hl, bc
        ret
gra_set_pen:                    ; A = pen
        and     #15
        ld      (gra_pen), a
        ret
gra_get_pen:
        ld      a, (gra_pen)
        ret
gra_plot_rel:
        push    bc
        call    gra_rel
        pop     bc
gra_plot_abs:                   ; DE = x, HL = y
        push    af
        push    bc
        push    de
        push    hl
        ld      (gra_x), de
        ld      (gra_y), hl
        call    to_pixels
        ld      (lx0), de
        ld      (ly0), hl
        call    cur_hide
        call    rom_off
        call    plot_px
        call    rom_restore
        call    cur_show
        jp      gra_done
gra_test_rel:
        push    bc
        call    gra_rel
        pop     bc
; GRA TEST ABSOLUTE: DE = x, HL = y -> A = the pen of that point (the paper
; pen 0 off the screen); the point becomes the current position.
gra_test_abs:
        push    bc
        push    de
        push    hl
        ld      (gra_x), de
        ld      (gra_y), hl
        call    to_pixels
        ld      (lx0), de
        ld      (ly0), hl
        call    cur_hide
        call    rom_off
        call    px_addr
        ld      e, #0
        jr      c, gt_done      ; off the screen
        ld      d, (hl)         ; screen byte
        ld      b, #4           ; pen bits 0..3
        ld      a, #1
gt_bit:
        push    af
        call    pen_byte
        and     c               ; this pixel
        and     d
        jr      z, gt_clear
        pop     af
        push    af
        or      e
        ld      e, a
gt_clear:
        pop     af
        add     a, a
        djnz    gt_bit
gt_done:
        call    rom_restore
        call    cur_show
        ld      a, e
        pop     hl
        pop     de
        pop     bc
        ret
gra_line_rel:
        push    bc
        call    gra_rel
        pop     bc
gra_line_abs:                   ; DE = x, HL = y: line from the current point
        push    af
        push    bc
        push    de
        push    hl
        push    hl
        push    de
        ld      de, (gra_x)     ; start point in pixels
        ld      hl, (gra_y)
        call    to_pixels
        ld      (lx0), de
        ld      (ly0), hl
        pop     de              ; end point
        pop     hl
        ld      (gra_x), de
        ld      (gra_y), hl
        call    to_pixels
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
        call    cur_hide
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
        call    cur_show
gra_done:
        pop     hl
        pop     de
        pop     bc
        pop     af
        ret

; DE = user x, HL = user y -> DE, HL = pixel x, pixel line from the bottom
; (arithmetic shifts, so points left of or below the screen stay negative).
to_pixels:
        sra     h
        rr      l
        ld      a, (scr_mode)
        cp      #2
        ret     z
        sra     d
        rr      e
        or      a
        ret     nz
        sra     d
        rr      e
        ret

; Pixel (lx0, ly0) -> HL = screen byte, C = mask of the pixel's bits; carry
; set if the point is off the screen. Keeps DE.
px_addr:
        push    de
        ld      hl, (lx0)
        bit     7, h
        jp      nz, pa_off
        ld      a, (scr_mode)   ; width = 160 << mode
        ld      de, #160
        or      a
        jr      z, pa_w
pa_wl:
        sla     e
        rl      d
        dec     a
        jr      nz, pa_wl
pa_w:
        or      a
        sbc     hl, de
        jr      nc, pa_off
        ld      hl, (ly0)
        bit     7, h
        jr      nz, pa_off
        ld      de, #200
        or      a
        sbc     hl, de
        jr      nc, pa_off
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
        ld      d, h
        ld      e, l
        add     hl, hl
        add     hl, hl
        add     hl, de
        ld      a, h
        add     a, b
        ld      h, a
        ld      de, (lx0)       ; + x / (8, 4, 2 pixels a byte)
        ld      a, (scr_mode)
        ld      b, a
        inc     b               ; mode + 1 shifts
        ld      a, #1           ; A = pixels per byte - 1, built alongside
pa_shift:
        srl     d
        rr      e
        dec     b
        jr      z, pa_sdone
        scf
        rla
        jr      pa_shift
pa_sdone:
        add     hl, de
        ld      b, a
        ld      a, (lx0)
        and     b               ; pixel within the byte
        ld      b, a
        push    hl
        ld      a, (scr_mode)
        ld      hl, #px_masks
        add     a, l
        ld      l, a
        jr      nc, pa_nc
        inc     h
pa_nc:
        ld      a, (hl)
        pop     hl
        inc     b
pa_mask:
        dec     b
        jr      z, pa_have
        srl     a
        jr      pa_mask
pa_have:
        ld      c, a
        pop     de
        or      a
        ret
pa_off:
        pop     de
        scf
        ret
; screen bits of the leftmost pixel of a byte, mode 0, 1, 2
px_masks:       .db     0xAA, 0x88, 0x80

; Set pixel (lx0, ly0) to gra_pen; off-screen points are ignored. The upper
; ROM must be off.
plot_px:
        call    px_addr
        ret     c
        ld      a, (gra_pen)
        call    pen_byte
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
