; SPDX-License-Identifier: BSD-3-Clause
; Open CPC firmware: a lower ROM for the Amstrad CPC 6128 written from the
; published hardware and firmware-interface documentation only (see
; PROVENANCE.md). No Amstrad or Locomotive code, table or font is used.
;
; Boot, the three screen modes (text in eight streams with windows and the
; documented control codes, a cursor blob, user-defined characters, graphics
; with an origin and a window: points, lines, fill, characters), flashing
; inks, its own font, keyboard and joystick scan, 300 Hz interrupt time base,
; a sound queue with amplitude and tone envelopes, noise, rendezvous and hold,
; and start-up of a foreground ROM in upper ROM slot 0, in the 6128's memory
; map with its low and high kernel jumpblocks (ROM state and selection,
; LOW JUMP). The main jumpblock carries the documented addresses of the
; entries implemented so far; the rest return immediately.

        .module cpcfw

; LD A,I with P/V = IFF2 that survives the NMOS Z80 quirk: when an interrupt
; is accepted right after LD A,I, P/V reads 0 although interrupts were
; enabled (the handler's EI has set IFF2 again by the time we read it twice).
; (From open-cpc-firmware PR #8.)
        .macro  ld_a_iff2 ?iff_ok
        ld      a, i
        jp      pe, iff_ok
        ld      a, i
iff_ok:
        .endm
        .area   _ROM (ABS)

; ---- RAM ---------------------------------------------------------------------
; The published 6128 memory map: &0000-&003F a RAM copy of the low kernel
; jumpblock (the restarts work whatever the ROM state); &0040-&ABFF the
; memory pool and &AC00-&B0FF the foreground program's static variables (a
; foreground ROM is entered with BC = &B0FF, DE = &0040, HL = &ABFF); the
; firmware's variables from &B100 (here &B100-&B502); the high kernel
; jumpblock at &B900 with its RAM routines after it; the main jumpblock at
; &BB00, the indirections at &BDCD-&BDF6; the machine stack below &C000.
ga_config       = 0xB102        ; last mode/ROM byte written to the gate array
ga_saved        = 0xB103        ; ROM state saved around screen reads
time            = 0xB104        ; 32-bit count of 300 Hz interrupts
ctl_code        = 0xB108        ; control code waiting for parameters
ctl_need        = 0xB109        ; parameters still to come
ctl_n           = 0xB10A        ; characters in ctl_buf
cur_shown       = 0xB10B        ; 1 while the cursor blob is on the screen
cur_addr        = 0xB10C        ; 2: cell address of the blob
cur_xor         = 0xB10E        ; byte the blob was drawn with
key_prev        = 0xB110        ; 10 matrix columns, previous scan (active low)
key_hit         = key_prev + 10 ; 10 columns: keys seen going down that KM TEST
                                ;   KEY has not reported yet (bit = 1)
key_now         = 0xB124        ; 10 matrix columns, current scan
kb_head         = 0xB12E        ; key buffer: next character to read 0..15
kb_tail         = 0xB12F        ;   next free place 0..15 (empty when equal)
gra_x           = 0xB130        ; graphics position, user coordinates
gra_y           = 0xB132        ;   (relative to the origin)
gra_pen         = 0xB134
gra_paper       = 0xB135
ctl_buf         = 0xB136        ; 10 bytes: a control code, its parameters
lx0             = 0xB140        ; line drawing state, pixel coordinates
ly0             = 0xB142
lx1             = 0xB144
ly1             = 0xB146
ldx             = 0xB148
ldy             = 0xB14A
lsx             = 0xB14C
lsy             = 0xB14E
lerr            = 0xB150
le2             = 0xB152
snd_div         = 0xB154        ; 300 Hz -> 100 Hz divider
kb_div          = 0xB155        ; 300 Hz -> 50 Hz keyboard scan divider
snd_mixer       = 0xB156        ; copy of sound chip register 7
snd_held        = 0xB157        ; 1 after SOUND HOLD
gra_back        = 0xB158        ; GRA SET BACK: 1 = transparent
gra_access      = 0xB159        ; SCR ACCESS: 0 fill, 1 XOR, 2 AND, 3 OR
mtab_on         = 0xB15A        ; 1 while a user matrix table is set
mtab_first      = 0xB15B        ; its first character
mtab_ptr        = 0xB15C        ; 2: its address
str_cur         = 0xB15E        ; the selected text stream 0..7
flash_phase     = 0xB15F        ; 0: first colours shown, 1: second
; the state of the selected stream (STR_SIZE bytes, saved per stream)
cur_x           = 0xB160        ; text cursor, physical column (signed)
cur_y           = 0xB161        ; text cursor, physical row (signed)
txt_pen         = 0xB162        ; text pen and paper (0..15, masked by mode)
txt_paper       = 0xB163
win_l           = 0xB164        ; text window, physical columns and rows
win_r           = 0xB165
win_t           = 0xB166
win_b           = 0xB167
cur_flags       = 0xB168        ; bit 0: TXT CUR OFF, bit 1: TXT CUR DISABLE
txt_graphic     = 0xB169        ; TXT SET GRAPHIC: text at the graphics cursor
txt_back        = 0xB16A        ; TXT SET BACK: 1 = transparent background
STR_SIZE        = 11
txt_mask        = 0xB16B        ; pen byte XOR paper byte
txt_fill        = 0xB16C        ; paper byte: every pixel in the paper ink
win_lbyte       = 0xB16D        ; window: first byte in a pixel line
win_wbytes      = 0xB16E        ; window: bytes per pixel line
scr_mode        = 0xB16F        ; 0, 1 or 2
scr_bpc         = 0xB170        ; bytes per character cell line: 4, 2, 1
scr_cols        = 0xB171        ; 20, 40, 80
org_x           = 0xB172        ; graphics origin, standard coordinates
org_y           = 0xB174
gw_l            = 0xB176        ; graphics window, pixels (inclusive):
gw_r            = 0xB178        ;   x left, right; y bottom, top (from
gw_b            = 0xB17A        ;   the bottom line)
gw_t            = 0xB17C
flash_count     = 0xB17E        ; 1/50 s left in this flash phase
brk_armed       = 0xB17F        ; KM ARM BREAK / KM DISARM BREAK
brk_block       = 0xB828        ; 7: the break event block
lrev            = 0xB830        ; line drawing: 1 while the first segment of a
                                ;   line drawn from its far end is to come
lend            = 0xB831        ; 1: leave out the point lex, ley (the start)
lex             = 0xB832        ; 2
ley             = 0xB834        ; 2
lf_xv           = 0xB852        ; 3: JP to the step in x (fast lines; after
lf_yv           = 0xB855        ; 3: JP to the step in y    out_name, fh_room)
lf_pv           = 0xB858        ; 3: JP to the write mode's point routine
lf_cnt          = 0xB85B        ; 2: points left after this one
lf_t            = 0xB85D        ; 2: the minor axis's threshold
ctl_table       = 0xB7C0        ; 96: the control code table (TXT GET CONTROLS)
roll_tab        = 0xB820        ; 8: each stream's roll count (TXT GET CURSOR)
snd_ch          = 0xB180        ; 3 channel blocks of CH_SIZE bytes
aenv_tab        = 0xB258        ; 15 amplitude envelopes x 16 bytes
str_save        = 0xB348        ; 8 streams x STR_SIZE bytes
ink_c1          = 0xB3A0        ; 17 first colours (inks 0-15, border)
ink_c2          = 0xB3B1        ; 17 second colours
flash_per       = 0xB3C2        ; 2: first, second period in 1/50 s
fill_pbg        = 0xB3C4        ; GRA FILL: graphics pen byte
fill_pbf        = 0xB3C5        ;   fill pen byte
fill_sp         = 0xB3C6        ;   2: next free stack entry
fill_end        = 0xB3C8        ;   2: end of the buffer
fill_ovf        = 0xB3CA        ;   1 if an entry did not fit
fill_xl         = 0xB3CB        ;   2: span left
fill_xr         = 0xB3CD        ;   2: span right
fill_y          = 0xB3CF        ;   span line
fill_run        = 0xB3D2        ;   1 inside a fillable run
rmask           = 0xB3D3        ; mask of the rightmost pixel of a byte
lmask           = 0xB3D4        ; and of the leftmost
wc_row          = 0xB3D5        ; GRA WR CHAR: glyph row byte
wc_n            = 0xB3D6        ;   rows left
wc_glyph        = 0xB3D7        ;   2: next glyph row
wc_x            = 0xB3D9        ;   2: pixel x of the character's left
fill_base       = 0xB3DB        ; GRA FILL: 2: start of the buffer
plot_wm         = 0xB3DD        ; write mode of the pixel being plotted
fill_bgb        = 0xB3DE        ; GRA FILL: the start pixel's pen as a byte
fill_ppb        = 0xB3DF        ;   pixels per byte
kbuf            = 0xB3E0        ; key buffer, 16 characters
rd_buf          = 0xB3F0        ; TXT RD CHAR: the cell as 8 matrix rows
kpend           = 0xB3F8        ; key seen going down at the last scan + 1 (0: none)
kpend_sh        = 0xB3F9        ;   1 if Shift was down at that scan
kret            = 0xB3FA        ; KM CHAR RETURN: 1 if a character waits
kret_c          = 0xB3FB        ;   the character
km_delay        = 0xB3FC        ; KM SET DELAY: repeat period, start-up delay
km_locks        = 0xB3FE        ; KM SET LOCKS: shift lock, caps lock
vdu_off         = 0xB100        ; TXT VDU DISABLE: 1 = characters not printed
bank_cfg        = 0xB101        ; KL BANK SWITCH: the RAM configuration
tenv_tab        = 0xB400        ; 15 tone envelopes x 16 bytes
rnd_seed        = 0xB4F0        ; REAL RND: 4-byte generator state
rnd_last        = 0xB4F4        ;   the last random real (5 bytes)
rom_sel         = 0xB500        ; the selected upper ROM (KL ROM SELECT)
lp_word         = 0xB501        ; 2: KL LOW PCHL's low address
FW_RAM          = 0xB100        ; firmware variables: &B100-&B8FF, zeroed at boot
FW_RAM_END      = 0xB900
HK              = 0xB900        ; high kernel jumpblock and its RAM routines
HK_END          = 0xBB00
HK2             = 0xB600        ; more kernel RAM routines (up to &B8FF)
HK2_END         = 0xB7C0        ; (then the control code table, the roll
                                ;   counts and the break event block; prn_table
                                ;   at &B89A)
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
C_EVT   = 69                    ; 2: the event SOUND ARM EVENT set (0: none)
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
SCR_SET_OFFSET  = 0xBC05
SCR_FILL_BOX    = 0xBC44
SCR_FLOOD_BOX   = 0xBC47
SCR_UNPACK      = 0xBC53
SCR_REPACK      = 0xBC56
SCR_PIXELS      = 0xBC5C
SCR_HORIZONTAL  = 0xBC5F
SCR_VERTICAL    = 0xBC62
SCR_SET_BASE    = 0xBC08
SCR_SET_POSITION = 0xBD55
SCR_CHAR_INVERT = 0xBC4A
SCR_HW_ROLL     = 0xBC4D
SCR_SW_ROLL     = 0xBC50
SCR_READ        = 0xBDE5
SCR_WRITE       = 0xBDE8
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
SOUND_ARM_EVENT = 0xBCB0
KM_GET_JOYSTICK = 0xBB24
TXT_SET_GRAPHIC = 0xBB63
TXT_SET_BACK    = 0xBB9F
TXT_GET_MATRIX  = 0xBBA5
TXT_SET_MATRIX  = 0xBBA8
TXT_SET_M_TABLE = 0xBBAB
TXT_GET_M_TABLE = 0xBBAE
TXT_STR_SELECT  = 0xBBB4
GRA_SET_ORIGIN  = 0xBBC9
GRA_GET_ORIGIN  = 0xBBCC
GRA_WIN_WIDTH   = 0xBBCF
GRA_WIN_HEIGHT  = 0xBBD2
GRA_GET_W_WIDTH = 0xBBD5
GRA_GET_W_HEIGHT = 0xBBD8
GRA_CLEAR_WINDOW = 0xBBDB
GRA_SET_PAPER   = 0xBBE4
GRA_GET_PAPER   = 0xBBE7
GRA_WR_CHAR     = 0xBBFC
SCR_GET_INK     = 0xBC35
SCR_GET_BORDER  = 0xBC3B
SCR_SET_FLASHING = 0xBC3E
SCR_GET_FLASHING = 0xBC41
SCR_ACCESS      = 0xBC59
SOUND_HOLD      = 0xBCB6
SOUND_CONTINUE  = 0xBCB9
MC_WAIT_FLYBACK = 0xBD19
KM_FLUSH        = 0xBD3D
GRA_SET_BACK    = 0xBD46
GRA_FILL        = 0xBD52
KM_INITIALISE   = 0xBB00
KM_RESET        = 0xBB03
KM_WAIT_KEY     = 0xBB18
KM_READ_KEY     = 0xBB1B
KM_ARM_BREAK    = 0xBB45
KM_DISARM_BREAK = 0xBB48
KM_BREAK_EVENT  = 0xBB4B
TXT_INITIALISE  = 0xBB4E
TXT_RESET       = 0xBB51
TXT_GET_CONTROLS = 0xBBB1
TXT_INVERSE     = 0xBB9C
GRA_INITIALISE  = 0xBBBA
GRA_RESET       = 0xBBBD
SCR_INITIALISE  = 0xBBFF
SCR_RESET       = 0xBC02
CAS_INITIALISE  = 0xBC65
CAS_NOISY       = 0xBC6B
CAS_START_MOTOR = 0xBC6E
CAS_STOP_MOTOR  = 0xBC71
CAS_RESTORE_MOTOR = 0xBC74
CAS_WRITE       = 0xBC9E
CAS_READ        = 0xBCA1
CAS_CHECK       = 0xBCA4
cas_mot         = 0xB578        ; the cassette motor: &10 on
scr_tmp         = 0xB57F
scr_base        = 0xB5FC        ; the screen's base (&C0: &C000)
scr_off         = 0xB5FD        ; 2: the screen offset (even, 0-&7FE)
lmask_n         = 0xB579        ; GRA SET LINE MASK, inverted
lfirst_n        = 0xB57A        ; GRA SET FIRST: 1 = leave out the first point
lskip           = 0xB57B
gl_vec          = 0xB57C        ; 3: JP to the line's point routine
GRA_SET_FIRST   = 0xBD49
GRA_DEFAULT     = 0xBD43
GRA_SET_LINE_MASK = 0xBD4C
MC_JUMP_RESTORE = 0xBD37
MC_SET_MODE     = 0xBD1C
MC_SET_INKS     = 0xBD25
TXT_RD_CHAR     = 0xBB60
KM_CHAR_RETURN  = 0xBB0C
KM_GET_STATE    = 0xBB21
KM_SET_DELAY    = 0xBB3F
KM_GET_DELAY    = 0xBB42
KM_SET_LOCKS    = 0xBD3A
TXT_VDU_ENABLE  = 0xBB54
TXT_VDU_DISABLE = 0xBB57
TXT_VALIDATE    = 0xBB87
TXT_GET_BACK    = 0xBBA2
TXT_ASK_STATE   = 0xBD40
GRA_FROM_USER   = 0xBD4F
SCR_GET_LOCATION = 0xBC0B
SCR_CLEAR       = 0xBC14
SCR_CHAR_LIMITS = 0xBC17
SCR_CHAR_POSITION = 0xBC1A
SCR_DOT_POSITION = 0xBC1D
SCR_NEXT_BYTE   = 0xBC20
SCR_PREV_BYTE   = 0xBC23
SCR_NEXT_LINE   = 0xBC26
SCR_PREV_LINE   = 0xBC29
SCR_INK_ENCODE  = 0xBC2C
SCR_INK_DECODE  = 0xBC2F
SCR_MODE_CLEAR  = 0xBDEB
CAS_IN_OPEN     = 0xBC77
CAS_RETURN      = 0xBC86
CAS_OUT_OPEN    = 0xBC8C
CAS_CATALOG     = 0xBC9B
CAS_IN_CLOSE    = 0xBC7A
CAS_IN_ABANDON  = 0xBC7D
CAS_IN_CHAR     = 0xBC80
CAS_IN_DIRECT   = 0xBC83
CAS_TEST_EOF    = 0xBC89
CAS_OUT_CLOSE   = 0xBC8F
CAS_OUT_ABANDON = 0xBC92
CAS_OUT_CHAR    = 0xBC95
CAS_OUT_DIRECT  = 0xBC98
KL_TIME_SET     = 0xBD10
KL_BANK_SWITCH  = 0xBD5B
MC_SCREEN_OFFSET = 0xBD1F
MC_CLEAR_INKS   = 0xBD22
MC_SOUND_REGISTER = 0xBD34
REAL_MOVE       = 0xBD61        ; maths entries of the 664/6128 table
REAL_RND        = 0xBD7F
REAL_RND0       = 0xBD8B
REAL_NEG        = 0xBD91
REAL_SGN        = 0xBD94
REAL_PI         = 0xBD9A
INTEGER_TO_REAL = 0xBD64
BINARY_TO_REAL  = 0xBD67
REAL_TO_INTEGER = 0xBD6A
REAL_TO_BINARY  = 0xBD6D
REAL_FIX        = 0xBD70
REAL_INT        = 0xBD73
REAL_TIMES_10_A = 0xBD79
REAL_ADD        = 0xBD7C
REAL_REV_SUB    = 0xBD82
REAL_MULT       = 0xBD85
REAL_DIV        = 0xBD88
REAL_COMPARE    = 0xBD8E
SET_ANGLE_MODE  = 0xBD97
REAL_SQR        = 0xBD9D
REAL_POWER      = 0xBDA0
REAL_LOG        = 0xBDA3
REAL_LOG10      = 0xBDA6
REAL_EXP        = 0xBDA9
REAL_SIN        = 0xBDAC
REAL_COS        = 0xBDAF
REAL_TAN        = 0xBDB2
REAL_ARCTAN     = 0xBDB5
KL_CHOKE_OFF    = 0xBCC8
KL_ROM_WALK     = 0xBCCB
KL_INIT_BACK    = 0xBCCE
TXT_SWAP_STREAMS = 0xBBB7
MC_RESET_PRINTER = 0xBD28
MC_PRINT_CHAR   = 0xBD2B
MC_BUSY_PRINTER = 0xBD2E
MC_SEND_PRINTER = 0xBD31
MC_PRINT_TRANSLATION = 0xBD58
MC_WAIT_PRINTER = 0xBDF1        ; indirection
KM_SET_EXPAND   = 0xBB0F
KM_GET_EXPAND   = 0xBB12
KM_EXP_BUFFER   = 0xBB15
KM_SET_TRANSLATE = 0xBB27
KM_GET_TRANSLATE = 0xBB2A
KM_SET_SHIFT    = 0xBB2D
KM_GET_SHIFT    = 0xBB30
KM_SET_CONTROL  = 0xBB33
KM_GET_CONTROL  = 0xBB36
KM_SET_REPEAT   = 0xBB39
KM_GET_REPEAT   = 0xBB3C
KL_LOG_EXT      = 0xBCD1
KL_FIND_COMMAND = 0xBCD4
KL_NEW_FRAME_FLY = 0xBCD7
KL_ADD_FRAME_FLY = 0xBCDA
KL_DEL_FRAME_FLY = 0xBCDD
KL_NEW_FAST_TICKER = 0xBCE0
KL_ADD_FAST_TICKER = 0xBCE3
KL_DEL_FAST_TICKER = 0xBCE6
KL_ADD_TICKER   = 0xBCE9
KL_DEL_TICKER   = 0xBCEC
KL_INIT_EVENT   = 0xBCEF
KL_EVENT        = 0xBCF2
KL_SYNC_RESET   = 0xBCF5
KL_DEL_SYNCHRONOUS = 0xBCF8
KL_NEXT_SYNC    = 0xBCFB
KL_DO_SYNC      = 0xBCFE
KL_DONE_SYNC    = 0xBD01
KL_EVENT_DISABLE = 0xBD04
KL_EVENT_ENABLE = 0xBD07
KL_DISARM_EVENT = 0xBD0A
TXT_DRAW_CURSOR = 0xBDCD
TXT_UNDRAW_CURSOR = 0xBDD0
TXT_WRITE_CHAR  = 0xBDD3
TXT_UNWRITE     = 0xBDD6
TXT_OUT_ACTION  = 0xBDD9
GRA_PLOT        = 0xBDDC
GRA_TEST        = 0xBDDF
GRA_LINE        = 0xBDE2
KM_TEST_KEY_IND = 0xBDEE

; ---- low kernel jumpblock (&0000-&003F) -------------------------------------
; The same bytes are in the ROM and, copied at boot, in RAM, so each entry
; works whether the lower ROM is enabled or not. Most of them go on into the
; high kernel's RAM routines (see hk_rom).
        .org    0x0000          ; RST 0 RESET ENTRY: lower ROM on, then boot
        ld      bc, #0x7F89
        out     (c), c
        jp      boot
        .org    0x0008          ; RST 1 LOW JUMP
        jp      hk_low_jump - hk2_rom + HK2
        jp      hk_low_pchl - hk2_rom + HK2 ; &000B KL LOW PCHL
        push    bc              ; &000E PCBC INSTRUCTION
        ret
        .org    0x0010          ; RST 2 SIDE CALL
        jp      hk_side_call - hk2_rom + HK2
        jp      hk_side_pchl - hk2_rom + HK2 ; &0013 KL SIDE PCHL
        push    de              ; &0016 PCDE INSTRUCTION
        ret
        .org    0x0018          ; RST 3 FAR CALL
        jp      hk_far_call - hk2_rom + HK2
        jp      hk_far_pchl - hk2_rom + HK2 ; &001B KL FAR PCHL
        jp      (hl)            ; &001E PCHL INSTRUCTION
        nop
        .org    0x0020          ; RST 4 RAM LAM: A = the RAM byte at HL
        jp      hk_ram_lam - hk2_rom + HK2
        jp      hk_far_icall - hk2_rom + HK2 ; &0023 KL FAR ICALL
        .org    0x0028          ; RST 5 FIRM JUMP: not provided
        jp      hk_skip2 - hk2_rom + HK2
        .org    0x0030          ; RST 6 USER RESTART: free for the user
        ret
        .org    0x0038          ; RST 7 INTERRUPT ENTRY
        jp      hk_irq - hk2_rom + HK2
        ret                     ; &003B EXT INTERRUPT: free for the user

; The interrupt, 300 times a second, called by hk_irq with the lower ROM
; enabled; hk_irq restores the ROM state and enables interrupts.
        .org    0x0040
irq_rom:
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
        call    ev_irq_enter    ; the fast ticker list
        ld      hl, #kb_div     ; every sixth tick (50 Hz): scan the keyboard
        dec     (hl)
        jr      nz, irq_sound
        ld      (hl), #6
        call    scan_raw
        call    key_scan
        call    flash_tick
        call    ev_tick         ; frame flyback and ticker lists
irq_sound:
        ld      hl, #snd_div    ; every third tick (100 Hz): the sound queues
        dec     (hl)
        jr      nz, irq_out
        ld      (hl), #3
        push    ix
        call    sound_tick
        pop     ix
irq_out:
        call    ev_irq_exit     ; asynchronous events kicked meanwhile
        pop     de
        pop     bc
        pop     hl
        pop     af
        ret

; (the room up to &0100)
; Firmware colour numbers 0..26 to gate-array hardware colour numbers, as
; listed in the published colour table.
hw_colours:
        .db     0x14, 0x04, 0x15, 0x1C, 0x18, 0x1D, 0x0C, 0x05, 0x0D
        .db     0x16, 0x06, 0x17, 0x1E, 0x00, 0x1F, 0x0E, 0x07, 0x0F
        .db     0x12, 0x02, 0x13, 0x1A, 0x19, 0x1B, 0x0A, 0x03, 0x0B

; CAS START MOTOR / CAS STOP MOTOR / CAS RESTORE MOTOR (A = a state from
; them): A = the previous state (bit 4: on), carry true.
cas_restore_motor:
        and     #0x10
        jr      cm_set
cas_start_motor:
        ld      a, #0x10
        jr      cm_set
cas_stop_motor:
        xor     a
cm_set: push    hl
        ld      hl, #cas_mot
        ld      b, (hl)
        ld      (hl), a
        ld      a, b
        pop     hl
        scf
        jp      motor_out       ; (which keeps the flags)

        .org    0x0100
boot:
        di
        im      1
        ld      sp, #0xC000
        ld      bc, #0x7FC0     ; gate array: default RAM configuration
        out     (c), c
        ld      a, #0x89        ; mode 1, lower ROM on, upper ROM off
        call    set_config
        ld      hl, #FW_RAM     ; firmware RAM to zero
        ld      de, #FW_RAM + 1
        ld      bc, #FW_RAM_END - FW_RAM - 1
        ld      (hl), #0
        ldir
        ld      a, #0xC0        ; the screen at &C000
        ld      (scr_base), a
        ld      hl, #0          ; no expansion buffer until the extension
        ld      (exp_buf), hl   ;   ROM sets one up
        ld      hl, #0          ; the low kernel jumpblock: ROM to RAM
        ld      de, #0
        ld      bc, #0x0040
        ldir
        ld      hl, #hk_rom     ; the high kernel jumpblock and routines
        ld      de, #HK
        ld      bc, #hk_end - hk_rom
        ldir
        ld      hl, #hk2_rom    ; the restarts' routines
        ld      de, #HK2
        ld      bc, #hk2_end - hk2_rom
        ldir
        ld      a, #1
        ld      (gra_pen), a
        ld      (txt_pen), a    ; text: pen 1 on paper 0
        ld      (cur_flags), a  ; cursor blob off until TXT CUR ON
        ld      (scr_mode), a
        ld      a, #6
        ld      (kb_div), a
        ld      hl, #0x1E02     ; KM GET DELAY: start-up delay 30, repeat 2
        ld      (km_delay), hl
        ld      hl, #0x6B43     ; REAL RND: any non-zero starting state
        ld      (rnd_seed), hl
        ld      hl, #0x9E37
        ld      (rnd_seed + 2), hl
        call    mode_params
        call    win_full
        call    txt_colours
        call    str_init_all
        call    txt_reset       ; the control code table
        call    gra_win_full
        ld      bc, #0xF782     ; PPI: port A out (sound chip data), B in, C out
        out     (c), c
        call    sound_init
        call    scr_reset       ; inks, border, flashing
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
        call    install_jumpblock
        call    km_tables_init
        ei
        ; A foreground ROM in upper slot 0 (type byte 0 at &C000, entry JP at
        ; &C006) takes over as documented: upper ROM selected and enabled,
        ; lower ROM disabled, SP = &C000, BC = the highest usable byte (&B0FF),
        ; DE and HL = the lowest and highest bytes of the memory pool (&0040,
        ; &ABFF; &AC00-&B0FF is left for the program's static variables).
        ld      bc, #0xDF00
        out     (c), c
        ld      a, #0x81        ; mode 1, lower and upper ROM on
        call    set_config
        ld      a, (0xC000)
        and     #0x7F
        jr      nz, no_upper
        ld      a, (0xC006)
        cp      #0xC3
        jr      nz, no_upper
        ld      a, #0x85        ; mode 1, upper ROM on, lower ROM off
        ld      (ga_config), a  ; (set from RAM by hk_enter)
        ld      bc, #0xB0FF
        ld      de, #0x0040
        ld      hl, #0xABFF
        jp      hk_enter - hk2_rom + HK2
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
; The main jumpblock (&BB00-&BDCC) is made of LOW JUMPs (RST 1, then the
; routine's address with bit 15 set: upper ROM disabled, lower ROM enabled,
; the previous state restored when the routine returns). The indirections
; (&BDCD-&BDF6) are plain JPs, as documented: the firmware calls them with
; its lower ROM already enabled.
JB_INDIR        = 0xBDCD
install_jumpblock:
        ld      hl, #JUMPBLOCK
        ld      de, #jb_targets
        ld      bc, #0          ; B: 256 entries, C: the entry number
jb_loop:
        ld      a, c
        cp      #(JB_INDIR - JUMPBLOCK) / 3
        ld      a, #0xCF        ; RST 1 (a LOW JUMP) ...
        jr      c, 1$
        ld      a, #0xC3        ; ... or JP for the indirections
1$:     ld      (hl), a
        inc     hl
        ld      a, (de)
        inc     de
        ld      (hl), a
        inc     hl
        ld      a, c
        cp      #(JB_INDIR - JUMPBLOCK) / 3
        ld      a, (de)
        inc     de
        jr      nc, 2$
        or      #0x80           ; upper ROM off, lower ROM on
2$:     ld      (hl), a
        inc     hl
        inc     c
        djnz    jb_loop
        ; The envelope data blocks may lie in ROM: these two keep the upper ROM
        ; as the caller has it.
        ld      hl, #SOUND_AMPL_ENV + 2
        res     7, (hl)
        ld      hl, #SOUND_TONE_ENV + 2
        res     7, (hl)
        ret
        .include "build/jumpblock.inc"
unimplemented:
        ret

; ---- keyboard ----------------------------------------------------------------
; Read all 10 matrix columns into key_now (bit = 0 means pressed); the
; interrupt handler calls it every 1/50 s. Keeps D.
scan_raw:                       ; (port C keeps the motor bit throughout)
        ld      bc, #0xF782     ; PPI: port A out, port C out
        out     (c), c
        ld      a, (cas_mot)
        ld      e, a
        ld      bc, #0xF40E     ; port A = sound chip register 14 (I/O port A)
        out     (c), c
        ld      b, #0xF6        ; latch the register number
        ld      a, #0xC0
        or      e
        out     (c), a
        out     (c), e
        ld      bc, #0xF792     ; PPI: port A in
        out     (c), c
        ld      hl, #key_now
        ld      a, #0x40        ; sound chip read + column 0
        or      e
        ld      e, a
sm_col:
        ld      b, #0xF6
        out     (c), e
        ld      b, #0xF4
        in      a, (c)
        ld      (hl), a
        inc     hl
        inc     e
        ld      a, e
        and     #0x0F
        cp      #0x0A
        jr      nz, sm_col
        ld      bc, #0xF782
        out     (c), c
        ld      bc, #0xF600
        out     (c), c
        ; (and on into motor_out: port C was rewritten)
motor_out:                      ; the cassette motor (PPI port C bit 4) as
        push    af              ;   cas_mot says; keeps every register
        push    bc
        ld      a, (cas_mot)    ; port C idle (no sound chip action, row 0)
        ld      bc, #0xF600     ;   with the motor bit
        out     (c), a
        pop     bc
        pop     af
        ret

; Interrupt, after each scan (50 Hz): every key that went down since the
; previous scan is put in the key buffer as its character (ESC as &FC, as
; documented); modifiers and unmapped positions are passed over, and keys
; are dropped while the buffer is full. A key is queued one scan after it
; is seen going down, with Shift if either scan saw Shift down, so a Shift
; that the matrix shows a scan later than the key still applies (as KM READ
; CHAR's debounce did when it scanned the keyboard itself).
key_scan:
        ld      a, (kpend)      ; the key seen at the last scan: queue it now
        or      a
        jr      z, ks_start
        dec     a
        ld      c, a
        xor     a
        ld      (kpend), a
        call    shift_now
        ld      hl, #kpend_sh
        or      (hl)
        ld      b, a
        ld      a, c
        call    key_queue
ks_start:
        ld      hl, #key_prev
        ld      de, #key_now
        ld      c, #0           ; column
ks_col:
        ld      a, (de)
        ld      b, (hl)
        ld      (hl), a
        cpl
        and     b               ; bits that were up and are now down
        jr      z, ks_next
        push    hl
        push    de
        ld      b, a
        ld      de, #10         ; remember them for KM TEST KEY (key_hit)
        add     hl, de
        or      (hl)
        ld      (hl), a
        ld      d, #0           ; line
ks_bit:
        srl     b
        jr      nc, ks_nb
        push    bc
        push    de
        ld      a, c            ; index = column * 8 + line
        add     a, a
        add     a, a
        add     a, a
        add     a, d
        call    key_defer
        pop     de
        pop     bc
ks_nb:
        inc     d
        ld      a, b
        or      a
        jr      nz, ks_bit
        pop     de
        pop     hl
ks_next:
        inc     hl
        inc     de
        inc     c
        ld      a, c
        cp      #10
        jr      nz, ks_col
        ret
; A = key index that went down at this scan: it waits a scan in kpend; a
; second key in the same scan pushes the waiting one out first.
key_defer:
        ld      c, a
        ld      a, (kpend)
        or      a
        jr      z, 1$
        dec     a
        push    bc
        ld      b, a
        call    shift_now
        ld      hl, #kpend_sh
        or      (hl)
        ld      e, a
        ld      a, b
        ld      b, e
        call    key_queue
        pop     bc
1$:     ld      a, c
        inc     a
        ld      (kpend), a
        call    shift_now
        ld      (kpend_sh), a
        ret
shift_now:                      ; A bit 0 = Shift, bit 1 = Control down in key_now
        push    bc
        ld      a, (key_now + SHIFT_COL)
        cpl
        ld      b, a
        ld      a, (key_now + CTRL_COL)
        cpl
        ld      c, a
        xor     a
        bit     SHIFT_BIT, b
        jr      z, 1$
        inc     a
1$:     bit     CTRL_BIT, c
        jr      z, 2$
        or      #2
2$:     pop     bc
        ret
; Shift lock shifts every key; CAPS LOCK (&FD) and shift lock (&FE) toggle
; the locks (KM GET STATE) and are not put in the buffer; with caps lock on
; a letter is a capital.
key_queue:                      ; A = key number, B = bit 0 Shift, bit 1 Control
        ld      e, a
        ld      d, #0
        ld      hl, #km_tab_ctrl
        bit     1, b            ; Control: the control table
        jr      nz, 1$
        ld      hl, #km_tab_plain
        ld      a, (km_locks)   ; shift lock
        or      b
        rra
        jr      nc, 1$
        ld      hl, #km_tab_shift
1$:     add     hl, de
        ld      a, (hl)
        cp      #0xFF
        ret     z               ; the ignore token (modifiers, unmapped keys)
        ld      hl, #km_locks + 1
        cp      #0xFD
        jr      z, 2$
        dec     hl
        cp      #0xFE
        jr      nz, 3$
2$:     ld      a, (hl)         ; toggle the lock
        cpl
        ld      (hl), a
        ret
3$:     ld      e, a
        sub     #'a'
        cp      #26
        jr      nc, 4$
        ld      a, (km_locks + 1)
        or      a
        jr      z, 4$
        res     5, e            ; caps lock: the capital
4$:     ld      a, e
        cp      #0xFC           ; ESC with break armed: the break event
        jr      nz, kb_put
        call    kb_put
        jp      km_break_event
kb_put:                         ; E = a character for the key buffer
        ld      a, (kb_tail)
        ld      c, a
        inc     a
        and     #15
        ld      hl, #kb_head
        cp      (hl)
        ret     z               ; full
        ld      b, #0
        ld      hl, #kbuf
        add     hl, bc
        ld      (hl), e         ; store, then publish the new tail
        ld      (kb_tail), a
        ret

; KM READ CHAR (and KM READ KEY): carry set and A = the next character in
; the key buffer; carry clear if it is empty. The interrupt fills the buffer,
; so keys typed while the caller is busy are kept.
km_read_char:
        ld      a, (kret)
        or      a
        jr      z, krc_buf
        xor     a
        ld      (kret), a
        ld      a, (kret_c)
        scf
        ret
krc_buf:
        push    bc
        push    hl
        ld      a, (kb_head)
        ld      hl, #kb_tail
        cp      (hl)
        jr      z, krc_none
        ld      c, a
        ld      b, #0
        ld      hl, #kbuf
        add     hl, bc
        inc     a
        and     #15
        ld      b, (hl)
        ld      (kb_head), a
        ld      a, b
        pop     hl
        pop     bc
        scf
        ret
krc_none:
        pop     hl
        pop     bc
        or      a
        ret

; A = 1 (Z clear) if the key with index A (column * 8 + line) is down in
; key_now, or went down at a scan since KM TEST KEY last asked about it (a
; tap shorter than the caller's polling interval is still seen, once); else
; A = 0 (Z set). Clears the key's key_hit bit. Keeps BC, DE, HL.
key_is_down:
        push    bc
        push    de
        push    hl
        ld      c, a
        srl     a
        srl     a
        srl     a
        ld      e, a            ; DE = column
        ld      d, #0
        ld      a, c
        and     #7
        ld      b, a
        ld      a, #1
        inc     b
kid_shift:
        dec     b
        jr      z, kid_mask
        add     a, a
        jr      kid_shift
kid_mask:
        ld      c, a            ; C = the key's bit
        ld      hl, #key_now
        add     hl, de
        ld      a, (hl)
        cpl
        and     c
        ld      b, a            ; B <> 0 while it is down
        ld      hl, #key_hit
        add     hl, de
        ld_a_iff2               ; P/V = interrupts enabled
        push    af
        di                      ; the scan sets key_hit bits
        ld      a, (hl)
        and     c
        or      b
        ld      b, a
        ld      a, c
        cpl
        and     (hl)
        ld      (hl), a
        pop     af
        jp      po, kid_di
        ei
kid_di:
        ld      a, b
        or      a
        jr      z, kid_out
        ld      a, #1
kid_out:
        or      a
        pop     hl
        pop     de
        pop     bc
        ret

; KM TEST KEY: A = key number (column * 8 + line). Returns Z clear if the
; key is down, and C = &20 while Shift is held (B is preserved). The state is
; that of the last keyboard scan, which the interrupt makes every 1/50 s, so
; this is cheap enough to poll (ESC, key 66, for a break). A key that went
; down since the last KM TEST KEY for it reads as down once, even if it is
; up again: a short tap is not lost between two polls.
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

; KM WAIT CHAR: wait for a character, return it in A. A caller that waits
; for typed input has seen the keys typed so far: they are not also reported
; to a later KM TEST KEY as taps (INKEY(n) right after RUN).
km_wait_char:
        call    km_read_char_x
        jr      nc, km_wait_char
        jp      hit_clear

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
        call    scr_off_zero    ; (the offset back to 0, as documented)
        call    mode_params
        call    txt_colours
        call    win_full
        call    clear_window
        call    str_reset_all
        call    gra_win_full
        call    gra_home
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
; byte as a symbol), 2/3 (cursor disable/enable), 4 (mode), 5 (the next byte
; at the graphics cursor), 7 (bell: ignored), 8/9/10/11 (cursor
; left/right/down/up), 12 (clear window), 13 (return), 14 (paper), 15 (pen),
; 16 (blank the character at the cursor), 17/18 (clear the line up to / from
; the cursor), 19/20 (clear the window up to / from the cursor), 22
; (transparent background on/off), 23 (graphics write mode), 24 (swap pen and
; paper), 25 (character matrix), 26 (window), 28 (ink), 29 (border), 30
; (home), 31 (move to column, row). Other codes are consumed with their
; parameters and ignored. With TXT SET GRAPHIC on, every code is drawn at the
; graphics cursor as a symbol.
; The jumpblock's TXT OUTPUT goes through the TXT OUT ACTION indirection
; (&BDD9), which a program may point elsewhere, as documented; the
; indirection's own routine is txt_output.
txt_output_jb:
        jp      TXT_OUT_ACTION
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
        ld      a, (txt_graphic)
        or      a
        ld      a, c
        jp      nz, gra_wr_char ; TXT SET GRAPHIC: every code is a symbol
        cp      #0x20
        jr      c, oc_control
oc_print:                       ; C = character
        ld      a, (vdu_off)
        or      a
        ret     nz
        push    bc
        call    validate
        pop     bc
        ld      a, c
        call    draw_char
        ld      hl, #cur_x
        inc     (hl)
        ret
oc_control:                     ; A = C = the code, first in the buffer
        ld      (ctl_buf), a
        call    ctl_entry
        ld      a, (hl)
        and     #0x0F           ; its parameter count
        ld      (ctl_need), a
        ld      a, #1
        ld      (ctl_n), a
        jr      z, oc_exec
        ret
oc_param:                       ; C = a parameter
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
; The buffer is complete: the routine in the control code table is entered
; with A = C = the last character, B = the characters in the buffer, HL =
; the buffer (the code first). A code with bit 7 of its count byte set is
; not obeyed while the VDU is disabled.
oc_exec:
        ld      a, (ctl_buf)
        call    ctl_entry
        bit     7, (hl)
        jr      z, 1$
        ld      a, (vdu_off)
        or      a
        ret     nz
1$:     inc     hl
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        push    de
        ld      a, (ctl_n)
        ld      b, a
        ld      a, c
        ld      hl, #ctl_buf
        ret
ctl_entry:                      ; A = a code -> HL = its table entry (C kept)
        ld      e, a
        add     a, a
        add     a, e
        ld      e, a
        ld      d, #0
        ld      hl, #ctl_table
        add     hl, de
        ret
; TXT RESET: the control code table as documented, no code half received.
txt_reset:
        push    af
        push    bc
        push    de
        push    hl
        ld      hl, #ctl_default
        ld      de, #ctl_table
        ld      bc, #96
        ldir
        xor     a
        ld      (ctl_need), a
        jp      txt_pop
; TXT GET CONTROLS: HL = the control code table (32 entries: the parameter
; count, bit 7 set if the code is not obeyed while the VDU is disabled; the
; routine's address).
txt_get_controls:
        ld      hl, #ctl_table
        ret
; the default table: the documented parameter counts and actions
ctl_default:
        .db     0x80
        .dw     cc_validate
        .db     0x81
        .dw     cc_symbol
        .db     0x80
        .dw     cc_disable
        .db     0x80
        .dw     cc_enable
        .db     0x81
        .dw     cc_mode
        .db     0x81
        .dw     gra_wr_char
        .db     0x00
        .dw     txt_vdu_enable
        .db     0x80
        .dw     cc_none
        .db     0x80
        .dw     cc_left
        .db     0x80
        .dw     cc_right
        .db     0x80
        .dw     cc_down
        .db     0x80
        .dw     cc_up
        .db     0x80
        .dw     cc_clear
        .db     0x80
        .dw     cc_return
        .db     0x81
        .dw     cc_paper
        .db     0x81
        .dw     cc_pen
        .db     0x80
        .dw     cc_blank
        .db     0x80
        .dw     cc_clr_sol
        .db     0x80
        .dw     cc_clr_eol
        .db     0x80
        .dw     cc_clr_sow
        .db     0x80
        .dw     cc_clr_eow
        .db     0x80
        .dw     txt_vdu_disable
        .db     0x81
        .dw     cc_back
        .db     0x81
        .dw     cc_access
        .db     0x80
        .dw     cc_swap
        .db     0x89
        .dw     cc_matrix
        .db     0x84
        .dw     cc_window
        .db     0x00
        .dw     cc_none
        .db     0x83
        .dw     cc_ink
        .db     0x82
        .dw     cc_border
        .db     0x80
        .dw     cc_home
        .db     0x82
        .dw     cc_locate

cc_validate:                    ; 0: the cursor into the window
        jp      validate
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
; The cursor moves (8-11) and CR bring the cursor into the window first;
; the place they move it to is only validated by what comes next (so a line
; feed on the last line scrolls when the next character is printed).
cc_left:
        call    validate
        ld      hl, #cur_x
        dec     (hl)
        ret
cc_right:
        call    validate
        ld      hl, #cur_x
        inc     (hl)
        ret
cc_down:
        call    validate
        ld      hl, #cur_y
        inc     (hl)
        ret
cc_up:
        call    validate
        ld      hl, #cur_y
        dec     (hl)
        ret
cc_return:
        call    validate
        ld      a, (win_l)
        ld      (cur_x), a
        ret
cc_clear:
        jp      clear_window
cc_blank:
        call    validate
        ld      a, #' '
        jp      draw_char
cc_clr_eol:                     ; 18: cursor to the end of the line
        call    validate
        ld      a, (cur_x)
        ld      d, a
        ld      a, (win_r)
        ld      e, a
        jr      blank_cols
cc_clr_sol:                     ; 17: start of the line to the cursor
        call    validate
        ld      a, (win_l)
        ld      d, a
        ld      a, (cur_x)
        ld      e, a
blank_cols:                     ; columns D..E of the cursor row to paper
        ld      a, (cur_x)
        push    af
        ld      a, (txt_back)
        push    af
        xor     a
        ld      (txt_back), a
1$:     ld      a, d
        ld      (cur_x), a
        push    de
        ld      a, #' '
        call    draw_char
        pop     de
        ld      a, d
        cp      e
        jr      z, 2$
        inc     d
        jr      1$
2$:     pop     af
        ld      (txt_back), a
        pop     af
        ld      (cur_x), a
        ret
cc_clr_sow:                     ; 19: window start to the cursor
        call    cc_clr_sol
        ld      a, (win_t)
        ld      d, a
        ld      a, (cur_y)
        cp      d
        ret     z
        dec     a
        ld      e, a
        jp      clear_rows
cc_clr_eow:                     ; 20: cursor to the window end
        call    cc_clr_eol
        ld      a, (win_b)
        ld      e, a
        ld      a, (cur_y)
        cp      e
        ret     z
        inc     a
        ld      d, a
        jp      clear_rows
cc_back:                        ; 22: transparent background on/off
        and     #1
        ld      (txt_back), a
        ret
cc_access:                      ; 23: graphics write mode
        jp      scr_access
cc_swap:                        ; 24: swap pen and paper
        ld      a, (txt_pen)
        ld      b, a
        ld      a, (txt_paper)
        ld      (txt_pen), a
        ld      a, b
        ld      (txt_paper), a
        jp      txt_colours
cc_matrix:                      ; 25: character, 8 matrix bytes
        ld      a, (ctl_buf + 1)
        ld      hl, #ctl_buf + 2
        jp      txt_set_matrix
cc_window:                      ; 26: left, right, top, bottom (from 1)
        ld      hl, #ctl_buf + 1
        ld      a, (hl)
        dec     a
        ld      d, a            ; (left and right in either order)
        inc     hl
        ld      a, (hl)
        dec     a
        ld      b, a
        inc     hl
        ld      a, (hl)
        dec     a
        ld      e, a
        inc     hl
        ld      a, (hl)
        dec     a
        ld      l, e
        ld      e, a
        ld      h, d
        ld      d, b
        jp      txt_win_enable
cc_ink:                         ; 28: ink, colour, flash colour
        ld      bc, (ctl_buf + 2)
        ld      a, b
        ld      b, c
        ld      c, a
        ld      a, (ctl_buf + 1)
        jp      scr_set_ink
cc_border:                      ; 29: colour, flash colour
        ld      bc, (ctl_buf + 1)
        ld      a, b
        ld      b, c
        ld      c, a
        jp      scr_set_border
cc_home:
        ld      a, (win_l)
        ld      (cur_x), a
        ld      a, (win_t)
        ld      (cur_y), a
        ret
cc_locate:                      ; 31: column, row from 1 within the window
        ld      hl, (ctl_buf + 1)
        ld      a, l
        ld      l, h
        ld      h, a
locate_hl:                      ; H = column, L = row from 1 in the window
        ld      a, (win_l)
        dec     a
        add     a, h
        ld      (cur_x), a
        ld      a, (win_t)
        dec     a
        add     a, l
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
        call    roll_dec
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
        call    roll_inc
        jp      scroll_down
; the current stream's roll count: one less for a scroll up, one more for a
; scroll down (TXT GET CURSOR). Every register kept.
roll_dec:
        push    af
        ld      a, #0xFF
        jr      roll_add
roll_inc:
        push    af
        ld      a, #1
roll_add:
        push    hl
        push    de
        ld      e, a
        ld      hl, #roll_tab
        ld      a, (str_cur)
        add     a, l
        ld      l, a
        ld      a, (hl)
        add     a, e
        ld      (hl), a
        pop     de
        pop     hl
        pop     af
        ret

; TXT WR CHAR: draw A at the cursor without obeying control codes.
txt_wr_char:
        push    af
        push    bc
        push    de
        push    hl
        call    cur_hide
        ld      c, a
        ld      a, (txt_graphic)
        or      a
        ld      a, c
        jr      z, 1$
        call    gra_wr_char
        jr      2$
1$:     call    oc_print
2$:     call    cur_show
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
        call    locate_hl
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
        push    hl
        ld      hl, #roll_tab   ; A = the roll count
        ld      a, (str_cur)
        add     a, l
        ld      l, a
        ld      a, (hl)
        pop     hl
        pop     bc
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
; TXT DRAW CURSOR / TXT UNDRAW CURSOR (indirections): the blob is an
; inverted patch, so each call inverts the cursor's cell (if the cursor is
; enabled and on): drawing it twice takes it away again.
cur_toggle:
        push    af
        ld      a, (cur_shown)
        or      a
        jr      z, 1$
        pop     af
        jr      cur_hide
1$:     pop     af
        ; on into cur_show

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
        inc     l
        call    z, scr_carry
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
        ld      b, #0
        add     hl, bc
        pop     bc
        xor     a
        jp      scr_place

; ---- screen addresses ---------------------------------------------------------
; The screen is 16 KiB at scr_base (&C000 at start), eight 2 KiB blocks, one
; per pixel line of a character row; within a block the bytes start at
; scr_off and wrap round (SCR SET OFFSET, SCR HW ROLL roll the screen so).
; HL = a byte's place (0-1999 from the top left, before the offset), A = its
; pixel line in the character row (0-7) -> HL = its address. Keeps BC, DE.
scr_place:
        push    de
        ld      de, (scr_off)
        add     hl, de
        add     a, a
        add     a, a
        add     a, a
        ld      e, a
        ld      a, h
        and     #7
        or      e
        ld      e, a
        ld      a, (scr_base)
        or      e
        ld      h, a
        pop     de
        ret
; after "inc l" gave zero: on into the next 256 bytes, round within the
; 2 KiB block. Keeps every register and flag but H.
scr_carry:
        inc     h
        push    af
        ld      a, h
        and     #7
        jr      nz, 1$
        ld      a, h
        sub     #8
        ld      h, a
1$:     pop     af
        ret
; HL = the next / the previous byte across, round within its block; keeps
; the flags and the other registers
scr_inc:
        push    af
        inc     l
        call    z, scr_carry
        pop     af
        ret
scr_dec:
        push    af
        ld      a, l
        or      a
        jr      nz, 1$
        ld      a, h
        and     #7
        jr      nz, 2$
        ld      a, h
        add     a, #8
        ld      h, a
2$:     dec     h
1$:     dec     l
        pop     af
        ret
; B bytes (1-255) from HL set to A, round within the block
scr_fill:
        push    bc
        push    de
        ld      e, a
        ld      a, h
        and     #7
        cp      #7
        jr      nz, 2$
        ld      a, l
        add     a, b
        jr      c, 3$           ; it may reach the block's end
2$:     ld      (hl), e         ; in one piece
        dec     b
        jr      z, 4$
        ld      c, b
        ld      b, #0
        ld      d, h
        ld      e, l
        inc     de
        ldir
        jr      4$
3$:     ld      (hl), e
        inc     l
        call    z, scr_carry
        djnz    3$
4$:     pop     de
        pop     bc
        ret
; B bytes (1-255) from HL to DE, both round within their blocks
scr_copy:
        push    bc
        ld      a, h
        or      d
        and     #7
        cp      #7
        jr      nz, 2$          ; neither in its block's last 256 bytes
        ld      a, h
        and     #7
        cp      #7
        jr      nz, 1$
        ld      a, l
        add     a, b
        jr      c, 3$
1$:     ld      a, d
        and     #7
        cp      #7
        jr      nz, 2$
        ld      a, e
        add     a, b
        jr      c, 3$
2$:     ld      c, b
        ld      b, #0
        ldir
        pop     bc
        ret
3$:     ld      a, (hl)
        ld      (de), a
        inc     l
        call    z, scr_carry
        inc     e
        jr      nz, 4$
        ex      de, hl
        call    scr_carry
        ex      de, hl
4$:     djnz    3$
        pop     bc
        ret
; HL = DE + a row's bytes (move_row), put back into DE's block
scr_src_fix:
        ld      a, h
        and     #7
        ld      h, a
        ld      a, d
        and     #0xF8
        or      h
        ld      h, a
        ret
; the screen offset back to 0 (SCR SET MODE, SCR CLEAR), to the CRTC too
scr_off_zero:
        push    hl
        ld      hl, #0
        ld      (scr_off), hl
        ld      a, (scr_base)
        call    mc_screen_offset
        pop     hl
        ret
; SCR SET OFFSET: HL = the offset (masked to even, &000-&7FE)
scr_set_offset:
        ld      a, h
        and     #7
        ld      h, a
        res     0, l
        call    cur_hide
        ld      (scr_off), hl
        ld      a, (scr_base)
scr_crtc:
        call    mc_screen_offset
        jp      cur_show
; SCR SET BASE: A = the base's high byte (masked to &00, &40, &80, &C0)
scr_set_base:
        and     #0xC0
        call    cur_hide
        ld      (scr_base), a
        ld      hl, (scr_off)
        jr      scr_crtc
; SCR SET POSITION: A = base, HL = offset for the firmware, the CRTC as it is
; (A, HL masked on exit)
scr_set_position:
        and     #0xC0
        ld      (scr_base), a
        push    af
        ld      a, h
        and     #7
        ld      h, a
        res     0, l
        ld      (scr_off), hl
        pop     af
        ret
; SCR HW ROLL: B = 0 down, else up; A = the ink byte for the new row. The
; offset moves by a row (80 bytes) and the row that appears is filled.
scr_hw_roll:
        push    af
        call    cur_hide
        ld      hl, (scr_off)
        ld      de, #80
        ld      a, b
        or      a
        jr      nz, 1$
        ld      de, #-80
1$:     add     hl, de
        ld      a, h
        and     #7
        ld      h, a
        ld      (scr_off), hl
        ld      a, (scr_base)
        call    mc_screen_offset
        ld      a, b            ; the new row: 24 up, 0 down
        or      a
        jr      z, 2$
        ld      a, #24
2$:     ld      l, a
        call    row_x80
        pop     af
        ld      c, a
        xor     a
3$:     push    af
        push    hl
        call    scr_place
        ld      a, c
        ld      b, #80
        call    scr_fill
        pop     hl
        pop     af
        inc     a
        cp      #8
        jr      nz, 3$
        jp      cur_show
; SCR SW ROLL: B = 0 down, else up; A = the ink byte; H, D = left, right
; columns; L, E = top, bottom rows: that area moves by a row, the new row
; filled. (The text window's settings are borrowed meanwhile.)
scr_sw_roll:
        ld      (scr_tmp), a
        push    bc
        ld      bc, (win_t)     ; win_t, win_b
        push    bc
        ld      bc, (win_lbyte) ; win_lbyte, win_wbytes
        push    bc
        ld      a, (txt_fill)
        push    af
        ld      a, l
        ld      (win_t), a
        ld      a, e
        ld      (win_b), a
        ld      a, h
        call    times_bpc
        ld      (win_lbyte), a
        ld      a, d
        sub     h
        inc     a
        call    times_bpc
        ld      (win_wbytes), a
        ld      a, (scr_tmp)
        ld      (txt_fill), a
        call    cur_hide
        ld      hl, #7
        add     hl, sp
        ld      a, (hl)         ; B: the direction
        or      a
        jr      z, 1$
        call    scroll_up
        jr      2$
1$:     call    scroll_down
2$:     call    cur_show
        pop     af
        ld      (txt_fill), a
        pop     bc
        ld      (win_lbyte), bc
        pop     bc
        ld      (win_t), bc
        pop     bc
        ret
; SCR CHAR INVERT: B, C = two encoded inks; H = column, L = row: the cell
; XORed with B XOR C.
scr_char_invert:
        ld      a, (cur_xor)
        push    af
        ld      a, b
        xor     c
        ld      (cur_xor), a
        ld      d, h
        ld      e, l
        call    cell_addr_de
        call    cur_xor_cell
        pop     af
        ld      (cur_xor), a
        ret
; SCR READ (indirection): HL = screen byte, C = a pixel's mask -> A = its ink
scr_read:
        push    de
        ld      a, (hl)
        and     c
        ld      d, a
        ld      e, #0
1$:     ld      a, e
        call    pen_byte
        and     c
        cp      d
        jr      z, 2$
        inc     e
        ld      a, e
        cp      #16
        jr      c, 1$
        ld      e, #0
2$:     ld      a, e
        pop     de
        ret
; SCR WRITE (indirection): HL = screen byte, C = pixel mask, B = encoded ink:
; the pixels set in the SCR ACCESS write mode. AF corrupt.
scr_write:
        push    de
        ld      a, b
        and     c
        ld      e, a            ; the ink's bits
        ld      a, (gra_access)
        or      a
        jr      nz, 1$
        ld      a, c            ; fill
        cpl
        and     (hl)
        or      e
        jr      9$
1$:     dec     a
        jr      nz, 2$
        ld      a, (hl)         ; XOR
        xor     e
        jr      9$
2$:     dec     a
        jr      nz, 3$
        ld      a, c            ; AND
        cpl
        or      e
        and     (hl)
        jr      9$
3$:     ld      a, (hl)         ; OR
        or      e
9$:     ld      (hl), a
        pop     de
        ret

; Draw character A at the (validated) cursor in the text pen on the paper.
; Each screen byte is paper ^ ((pen ^ paper) & pixels), with pen ^ paper in C
; and the paper byte in B. A cell's 8 pixel lines are &800 apart; the last
; step carries out of &FFxx, which ends the loop.
draw_char:
        call    rom_off         ; a transparent background reads the screen
        call    dc_body
        jp      rom_restore
dc_body:
        call    get_matrix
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
        call    dc_put
        inc     de
        ld      a, h
        add     a, #0x08
        ld      h, a
        and     #0x38
        jr      nz, dc_m2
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
        call    dc_put
        push    hl
        inc     l
        call    z, scr_carry
        ld      a, e
        and     #0x0F
        ld      d, a
        rlca
        rlca
        rlca
        rlca
        or      d
        call    dc_put
        pop     hl
        pop     de
        inc     de
        ld      a, h
        add     a, #0x08
        ld      h, a
        and     #0x38
        jr      nz, dc_m1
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
        call    dc_put
        inc     l
        call    z, scr_carry
        dec     d
        jr      nz, dc_m0b
        pop     hl
        pop     de
        inc     de
        ld      a, h
        add     a, #0x08
        ld      h, a
        and     #0x38
        jr      nz, dc_m0
        ret

; A = the glyph's pixels in the byte at HL: write them in the pen (B =
; paper byte, C = pen XOR paper), the rest in the paper, or left alone when
; the background is transparent (TXT SET BACK). Keeps BC, DE.
dc_put:
        push    de
        ld      e, a
        ld      a, (txt_back)
        or      a
        jr      nz, dp_tr
        ld      a, e
        and     c
        xor     b
        ld      (hl), a
        pop     de
        ret
dp_tr:
        ld      a, e
        cpl
        and     (hl)
        ld      d, a
        ld      a, b
        xor     c
        and     e
        or      d
        ld      (hl), a
        pop     de
        ret

; TXT SET PEN: A = pen. TXT SET PAPER: A = paper. Pens 0..15; a mode uses
; the low bits it has (0..1 in mode 2, 0..3 in mode 1).
txt_set_pen:
        push    af
        push    bc
        call    pen_mask
        call    cur_hide
        ld      (txt_pen), a
        jr      txt_set_done
txt_set_paper:
        push    af
        push    bc
        call    pen_mask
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
        ld      a, (win_wbytes)
        ld      b, a
        ld      a, (txt_fill)
        call    scr_fill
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

; A = row -> HL = the screen address of row * 80 + win_lbyte. Keeps BC, DE.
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
        ld      d, #0
        add     hl, de
        pop     de
        xor     a
        jp      scr_place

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
        call    scr_src_fix
        ld      a, (win_wbytes)
        ld      b, a
        call    scr_copy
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
psg_write::                     ; (every port C value keeps the motor bit)
        push    bc
        push    hl
        ld      hl, #cas_mot
        ld      b, #0xF4        ; register number
        out     (c), c
        ld      b, #0xF6
        ld      c, (hl)
        set     7, c            ; latch address
        set     6, c
        out     (c), c
        ld      c, (hl)
        out     (c), c
        ld      b, #0xF4        ; data
        out     (c), a
        ld      b, #0xF6
        ld      c, (hl)
        set     7, c            ; write
        out     (c), c
        ld      c, (hl)
        out     (c), c
        pop     hl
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
        xor     a
        ld      (snd_held), a
        ld      a, #0x3F        ; tones and noise off, I/O port A input
        ld      (snd_mixer), a
        ld      c, #7
        call    psg_write
        ld      ix, #snd_ch
        ld      b, #3
ss_ch:
        xor     a
        ld      C_QN(ix), a
        ld      C_EVT(ix), a    ; no sound event armed
        ld      C_EVT + 1(ix), a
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
; SOUND ARM EVENT: A = a channel bit, HL = an event block, kicked (once) as
; soon as the channel's queue has room: at once if it has room now.
sound_arm_event:
        push    bc
        push    de
        push    hl
        push    ix
        di
        call    ch_of_bit
        ld      C_EVT(ix), l
        ld      C_EVT + 1(ix), h
        ld      a, C_QN(ix)
        cp      #QLEN
        call    c, snd_kick
        ei
        jp      snd_pop
; IX = a channel with room in its queue: kick the event armed for it, once.
snd_kick:
        push    af
        push    bc
        push    de
        push    hl
        ld      l, C_EVT(ix)
        ld      h, C_EVT + 1(ix)
        ld      a, h
        or      l
        jr      z, 1$
        xor     a
        ld      C_EVT(ix), a
        ld      C_EVT + 1(ix), a
        call    kl_event
1$:     pop     hl
        pop     de
        pop     bc
        pop     af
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
        ld      bc, #16         ; the length of an envelope
        scf
        ret

; Interrupt part, 100 times a second.
sound_tick:
        ld      a, (snd_held)
        or      a
        ret     nz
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
        ld      a, C_BIT(ix)    ; B = this channel's rendezvous bit
        add     a, a
        add     a, a
        add     a, a
        ld      b, a
        cpl
        and     (hl)
        and     #0x38           ; C = the other channels named
        jr      z, s_go
        ld      c, a
        push    ix
        ld      ix, #snd_ch
        ld      e, #0x08
rv_chk:                         ; each named channel must be free and have
        ld      a, e            ; at its head a sound, not held, that names
        and     c               ; this channel back
        jr      z, rv_next
        ld      a, C_ACT(ix)
        or      a
        jr      nz, rv_fail
        ld      a, C_QN(ix)
        or      a
        jr      z, rv_fail
        ld      a, C_QH(ix)
        call    q_entry
        ld      a, (hl)
        bit     6, a
        jr      nz, rv_fail
        and     b
        jr      z, rv_fail
rv_next:
        push    de
        ld      de, #CH_SIZE
        add     ix, de
        pop     de
        sla     e
        bit     6, e
        jr      z, rv_chk
        ld      ix, #snd_ch     ; all there: start them together
        ld      e, #0x08
rv_go:
        ld      a, e
        and     c
        jr      z, rv_gn
        push    bc
        push    de
        call    s_go
        pop     de
        pop     bc
rv_gn:
        push    de
        ld      de, #CH_SIZE
        add     ix, de
        pop     de
        sla     e
        bit     6, e
        jr      z, rv_go
        pop     ix
        jr      s_go
rv_fail:
        pop     ix
        ret
s_go:                           ; start the sound at the head of IX's queue
        ld      a, C_QH(ix)
        call    q_entry
        ld      a, C_QH(ix)
        inc     a
        and     #QLEN - 1
        ld      C_QH(ix), a
        dec     C_QN(ix)
        call    snd_kick        ; room in the queue now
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
; set_config runs in the lower ROM, so the lower ROM stays enabled whatever
; A says (a caller may have switched it in without telling ga_config, as a
; program calling an indirection directly must).
set_config:                     ; A = mode/ROM byte (0x80 | flags | mode)
        push    bc
        and     #0xFB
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
gra_set_pen:                    ; A = pen, masked to the mode
        call    pen_mask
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
        call    user_px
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
; GRA TEST ABSOLUTE: DE = x, HL = y -> A = the pen of that point (the
; graphics paper outside the graphics window); the point becomes the current
; position.
gra_test_abs:
        push    bc
        push    de
        push    hl
        ld      (gra_x), de
        ld      (gra_y), hl
        call    user_px
        ld      (lx0), de
        ld      (ly0), hl
        call    cur_hide
        call    rom_off
        call    px_addr
        ld      e, #0
        jr      nc, gt_in
        ld      a, (gra_paper)  ; outside the window
        ld      e, a
        jr      gt_done
gt_in:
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
        call    user_px
        ld      (lx0), de
        ld      (ly0), hl
        pop     de              ; end point
        pop     hl
        ld      (gra_x), de
        ld      (gra_y), hl
        call    user_px
        ld      (lx1), de
        ld      (ly1), hl
        call    cur_hide
        call    rom_off
        call    line_draw
        call    rom_restore
        call    cur_show
        jp      gra_done

; A line is drawn from the end with the smaller coordinate along its longer
; axis (pixels), so it is the same set of points, and its line mask starts at
; the same end, whichever way it is given; GRA SET FIRST still leaves out the
; point it starts from (the current position).
line_draw:
        xor     a
        ld      (lrev), a
        ld      (lend), a
        ld      hl, (lx1)       ; |dx| and the sign of x1 - x0
        ld      de, (lx0)
        call    l_absdiff
        push    bc
        push    hl
        ld      hl, (ly1)
        ld      de, (ly0)
        call    l_absdiff       ; HL = |dy|, BC = the sign of y1 - y0
        pop     de              ; DE = |dx|
        or      a
        sbc     hl, de          ; carry: |dy| < |dx|, x the longer axis
        pop     hl              ; H: the sign of x1 - x0
        jr      c, 1$
        jr      z, 1$           ; (a tie: x)
        ld      h, b            ; y the longer axis
1$:     bit     7, h
        jp      z, line_seg     ; x0 < x1 (or y0 < y1): as it is
        ld      hl, (lx0)       ; from the other end
        ld      de, (lx1)
        ld      (lx0), de
        ld      (lx1), hl
        ld      (lex), hl
        ld      hl, (ly0)
        ld      de, (ly1)
        ld      (ly0), de
        ld      (ly1), hl
        ld      (ley), hl
        ld      a, (lfirst_n)   ; GRA SET FIRST: the last point left out
        ld      (lend), a
        ld      a, #1
        ld      (lrev), a
        jp      line_seg

; Draw the line (lx0, ly0)-(lx1, ly1), in pixels: nothing if both ends lie
; beyond the same edge of the window; a long line is drawn as two halves,
; so the plotting below never sees a difference that overflows 16 bits.
line_seg:
        ld      hl, (lx0)
        ld      de, (gw_l)
        call    lt_s
        jr      nc, 1$
        ld      hl, (lx1)
        call    lt_s
        ret     c               ; both left of the window
1$:     ld      de, (lx0)
        ld      hl, (gw_r)
        call    lt_s
        jr      nc, 2$
        ld      de, (lx1)
        call    lt_s
        ret     c               ; both right of it
2$:     ld      hl, (ly0)
        ld      de, (gw_b)
        call    lt_s
        jr      nc, 3$
        ld      hl, (ly1)
        call    lt_s
        ret     c               ; both below
3$:     ld      de, (ly0)
        ld      hl, (gw_t)
        call    lt_s
        jr      nc, 4$
        ld      de, (ly1)
        call    lt_s
        ret     c               ; both above
4$:     ld      hl, (lx0)       ; |x1 - x0| / 2 and |y1 - y0| / 2 below 512?
        ld      de, (lx1)
        call    half_diff
        jr      nc, ls_split
        ld      hl, (ly0)
        ld      de, (ly1)
        call    half_diff
        jr      c, line_bres
ls_split:
        ld      hl, (lx0)       ; DE = x0 / 2 + x1 / 2
        sra     h
        rr      l
        ex      de, hl
        ld      hl, (lx1)
        sra     h
        rr      l
        add     hl, de
        ex      de, hl
        ld      hl, (ly0)       ; BC = y0 / 2 + y1 / 2
        sra     h
        rr      l
        ld      b, h
        ld      c, l
        ld      hl, (ly1)
        sra     h
        rr      l
        add     hl, bc
        ld      b, h
        ld      c, l
        ld      hl, (lx1)
        push    hl
        ld      hl, (ly1)
        push    hl
        push    de
        push    bc
        ld      (lx1), de
        ld      (ly1), bc
        call    line_seg
        pop     hl
        ld      (ly0), hl
        pop     hl
        ld      (lx0), hl
        pop     hl
        ld      (ly1), hl
        pop     hl
        ld      (lx1), hl
        jp      line_seg
; HL, DE -> carry set if |DE / 2 - HL / 2| < 512
half_diff:
        sra     h
        rr      l
        sra     d
        rr      e
        or      a
        sbc     hl, de
        bit     7, h
        jr      z, 1$
        ex      de, hl
        ld      hl, #0
        or      a
        sbc     hl, de
1$:     ld      a, h
        cp      #2
        ret
; Bresenham from (lx0, ly0) to (lx1, ly1), every point through plot_px.
line_bres:
        ld      hl, (lx1)       ; dx = |x1 - x0|, sx = sign
        ld      de, (lx0)
        call    l_absdiff
        ld      (ldx), hl
        ld      (lsx), bc
        ld      hl, (ly1)       ; dy = -|y1 - y0|, sy = sign
        ld      de, (ly0)
        call    l_absdiff
        ex      de, hl          ; DE = |dy|
        ld      hl, #0
        or      a
        sbc     hl, de
        ld      (ldy), hl
        ld      (lsy), bc
        ld      de, (ldx)       ; err = dx + dy
        add     hl, de
        ld      (lerr), hl
        ld      hl, (lmask_n)   ; L: the mask, H: GRA SET FIRST's flag
        ld      a, (lrev)       ; the first segment of a line drawn from
        or      a               ;   its far end: its first point is drawn
        ld      a, h            ;   (the last one is left out instead)
        jr      z, 2$
        xor     a
        ld      (lrev), a
2$:     ld      (lskip), a      ; a solid line with its first point: every
        or      l               ;   point straight to plot_px (no slower
        ld      hl, #plot_px    ;   than before the mask), else line_px
        jr      z, 1$
        ld      hl, #line_px
1$:     ld      a, #0xC3        ; JP, in RAM at gl_vec
        ld      (gl_vec), a
        ld      (gl_vec + 1), hl
        call    lf_try          ; inside the window: the fast way
        ret     nc
gl_loop:
        ld      hl, (lx0)
        ld      de, (lx1)
        or      a
        sbc     hl, de
        jr      nz, gl_plot
        ld      hl, (ly0)
        ld      de, (ly1)
        or      a
        sbc     hl, de
        jr      z, gl_last
gl_plot:
        call    gl_vec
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
gl_last:                        ; the segment's last point: left out if it
        ld      a, (lend)       ;   is where a line drawn from its far end
        or      a               ;   started and GRA SET FIRST says so
        jp      z, gl_vec
        ld      hl, (lex)
        ld      de, (lx0)
        or      a
        sbc     hl, de
        jp      nz, gl_vec
        ld      hl, (ley)
        ld      de, (ly0)
        or      a
        sbc     hl, de
        jp      nz, gl_vec
        ret
gra_done:
        pop     hl
        pop     de
        pop     bc
        pop     af
        ret

; The fast way for a line segment with both ends inside the graphics window
; (so every point is): the same Bresenham steps as gl_loop, but the screen
; address and pixel mask are carried from point to point (px_next, px_prev,
; scr_next_line, scr_prev_line) instead of worked out for each, and the
; write mode's routine is chosen once. Carry true if not taken.
lf_try:
        ld      hl, (ldy)       ; DE = |dy|
        ex      de, hl
        ld      hl, #0
        or      a
        sbc     hl, de
        ex      de, hl
        ld      hl, (ldx)
        call    lt_s            ; carry: dx < |dy|, y the longer axis
        push    af
        jr      nc, 4$
        ex      de, hl
4$:     ld      (lf_cnt), hl    ; points after the first: the longer side
        ld      a, h            ; a single point: the other way is as quick
        or      a
        jr      nz, 7$
        ld      a, l
        cp      #1
        jr      nc, 7$
        pop     af
        scf
        ret
7$:     pop     af
        jr      c, 5$
        ld      hl, (ldx)       ; x the longer: y steps when 2 err <= dx,
        sra     h               ;   err <= dx / 2: err - (dx / 2 + 1) < 0
        rr      l
        inc     hl
        ld      bc, #lf_xmaj
        jr      6$
5$:     ld      hl, (lf_cnt)    ; y the longer: x steps when 2 err >= dy,
        ex      de, hl          ;   err >= -(|dy| / 2)
        srl     d
        rr      e
        ld      hl, #0
        or      a
        sbc     hl, de
        ld      bc, #lf_ymaj
6$:     ld      (lf_t), hl
        push    bc              ; (the loop, entered with RET)
        ld      de, (lx0)       ; both ends inside the graphics window
        ld      hl, (ly0)
        call    pt_in
        jr      c, 8$
        ld      de, (lx1)
        ld      hl, (ly1)
        call    pt_in
        jr      nc, 9$
8$:     pop     bc
        ret
9$:     call    mode_masks
        ld      a, #0xC3
        ld      (lf_xv), a
        ld      (lf_yv), a
        ld      (lf_pv), a
        ld      hl, #px_next    ; x: right or left
        ld      a, (lsx + 1)
        rla
        jr      nc, 1$
        ld      hl, #px_prev
1$:     ld      (lf_xv + 1), hl
        ld      hl, #scr_prev_line      ; y: up or down the screen
        ld      a, (lsy + 1)
        rla
        jr      nc, 2$
        ld      hl, #scr_next_line
2$:     ld      (lf_yv + 1), hl
        ld      a, (gra_access) ; the write mode's point routine
        add     a, a
        ld      hl, #pf_modes
        call    add_hl_a
        ld      a, (hl)
        inc     hl
        ld      h, (hl)
        ld      l, a
        ld      (lf_pv + 1), hl
        ld      a, (lskip)      ; every point in the pen: straight to it
        ld      hl, #lmask_n
        or      (hl)
        ld      hl, (lf_pv + 1)
        jr      z, 3$
        ld      a, (gra_paper)  ; else through the mask (and the first
        call    pen_byte        ;   point), with the paper for its 0 bits
        ld      (fill_bgb), a   ;   (fill_bgb is free while a line is drawn)
        ld      hl, #pf_gen
3$:     ld      (gl_vec + 1), hl
        ld      a, (gra_pen)
        call    pen_byte
        push    af
        call    px_raw          ; HL, C: the first point
        pop     af
        ld      b, a            ; B: the pen in every pixel of a byte
        ld      de, (lerr)      ; DE: err
        ret                     ; to the loop
; x the longer axis: x steps every time
lf_xmaj:
        ld      a, (lf_cnt)     ; points left: none, the last
        sub     #1
        ld      (lf_cnt), a
        jr      nc, 1$
        ld      a, (lf_cnt + 1)
        sub     #1
        ld      (lf_cnt + 1), a
        jr      c, lf_last
1$:     call    gl_vec
        push    hl              ; the screen address
        ex      de, hl          ; HL = err
        push    hl
        ld      de, (lf_t)
        or      a
        sbc     hl, de          ; negative: a step in y
        pop     hl
        ld      de, (ldy)
        add     hl, de
        jp      p, 2$
        ld      de, (ldx)
        add     hl, de
        ex      de, hl
        pop     hl
        call    lf_yv
        jr      3$
2$:     ex      de, hl
        pop     hl
3$:     call    lf_xv
        jr      lf_xmaj
; y the longer axis: y steps every time
lf_ymaj:
        ld      a, (lf_cnt)
        sub     #1
        ld      (lf_cnt), a
        jr      nc, 1$
        ld      a, (lf_cnt + 1)
        sub     #1
        ld      (lf_cnt + 1), a
        jr      c, lf_last
1$:     call    gl_vec
        push    hl              ; the screen address
        ex      de, hl          ; HL = err
        push    hl
        ld      de, (lf_t)
        or      a
        sbc     hl, de          ; not negative: a step in x
        pop     hl
        ld      de, (ldx)
        add     hl, de
        jp      m, 2$
        ld      de, (ldy)
        add     hl, de
        ex      de, hl
        pop     hl
        call    lf_xv
        jr      3$
2$:     ex      de, hl
        pop     hl
3$:     call    lf_yv
        jr      lf_ymaj
lf_last:                        ; the last point: left out if it is where a
        ld      a, (lend)       ;   line drawn from its far end started and
        or      a               ;   GRA SET FIRST says so
        jr      z, 5$
        push    hl
        ld      hl, (lex)
        ld      de, (lx1)
        or      a
        sbc     hl, de
        jr      nz, 6$
        ld      hl, (ley)
        ld      de, (ly1)
        or      a
        sbc     hl, de
6$:     pop     hl
        jr      z, 7$
5$:     call    gl_vec
7$:     ld      hl, (lx1)       ; the segment's end is the current point
        ld      (lx0), hl
        ld      hl, (ly1)
        ld      (ly0), hl
        or      a
        ret
; DE = x, HL = y (pixels) -> carry true if outside the graphics window
pt_in:
        push    hl
        ex      de, hl
        ld      de, (gw_l)
        call    lt_s
        jr      c, 1$
        ex      de, hl
        ld      hl, (gw_r)
        call    lt_s
        jr      c, 1$
        pop     hl
        ld      de, (gw_b)
        call    lt_s
        ret     c
        ex      de, hl
        ld      hl, (gw_t)
        jp      lt_s
1$:     pop     hl
        scf
        ret
; the point routines: HL = the byte, C = the pixel's mask, B = the pen in
; every pixel; A corrupt, the rest kept
pf_modes:
        .dw     pf_fill, pf_xor, pf_and, pf_or
pf_fill:
        ld      a, (hl)
        xor     b
        and     c
        xor     (hl)
        ld      (hl), a
        ret
pf_xor:
        ld      a, b
        and     c
        xor     (hl)
        ld      (hl), a
        ret
pf_and:
        ld      a, c
        cpl
        or      b
        and     (hl)
        ld      (hl), a
        ret
pf_or:
        ld      a, b
        and     c
        or      (hl)
        ld      (hl), a
        ret
; with the line mask or the first point left out (as line_px)
pf_gen:
        ld      a, (lskip)
        or      a
        jr      z, 1$
        xor     a
        ld      (lskip), a
        ret
1$:     ld      a, (lmask_n)
        rlca
        ld      (lmask_n), a
        jp      nc, lf_pv       ; a 1 in the mask: the pen
        ld      a, (gra_back)   ; a 0: the paper, unless transparent
        or      a
        ret     nz
        push    bc
        ld      a, (fill_bgb)
        ld      b, a
        call    lf_pv
        pop     bc
        ret

; DE = user x, HL = user y (relative to the origin) -> DE, HL = pixel x,
; pixel line from the bottom (arithmetic shifts, so points left of or below
; the screen stay negative). Keeps BC.
user_px:
        push    bc
        ld      bc, (org_y)
        add     hl, bc
        ex      de, hl
        ld      bc, (org_x)
        add     hl, bc
        ex      de, hl
        pop     bc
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
; set if the point is outside the graphics window. Keeps DE.
px_addr:
        push    de
        ld      hl, (lx0)
        ld      de, (gw_l)
        call    lt_s
        jp      c, pa_off
        ex      de, hl
        ld      hl, (gw_r)
        call    lt_s
        jr      c, pa_off
        ld      hl, (ly0)
        ld      de, (gw_b)
        call    lt_s
        jr      c, pa_off
        ex      de, hl
        ld      hl, (gw_t)
        call    lt_s
        jr      c, pa_off
        pop     de
; The same without the window check (the point must be on the screen).
px_raw:
        push    de
        ld      a, (ly0)        ; screen row from the top
        ld      c, a
        ld      a, #199
        sub     c
        ld      c, a
        and     #7              ; pixel line within the character row
        add     a, a
        add     a, a
        add     a, a
        ld      b, a
        ld      a, (scr_base)
        or      b
        ld      b, a            ; the line's block: base + line * &800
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
        ld      c, b            ; (kept in C)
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
        ld      de, (scr_off)   ; + the offset, round within the block
        add     hl, de
        ld      b, a
        ld      a, h
        and     #7
        or      c
        ld      h, a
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

; GRA DEFAULT: fill write mode, opaque background, the first point of each
; line plotted, a solid line mask
gra_default:
        ld      hl, #0
        ld      (gra_back), hl  ; and gra_access
        ld      (lmask_n), hl   ; and lfirst_n
        ret
; GRA SET LINE MASK: A = the mask (bit 7 first, repeated along a line)
gra_set_line_mask:
        cpl
        ld      (lmask_n), a
        ret
; GRA SET FIRST: A = 0 leaves out the first point of each line
gra_set_first:
        sub     #1
        sbc     a, a            ; &FF if A was 0
        ld      (lfirst_n), a
        ret
; HL = |HL - DE|, BC = its sign (1 or -1)
l_absdiff:
        or      a
        sbc     hl, de
        ld      bc, #1
        bit     7, h
        ret     z
        ex      de, hl
        ld      hl, #0
        or      a
        sbc     hl, de
        dec     bc
        dec     bc
        ret
; A point of a line: left out if it is the first and GRA SET FIRST said so;
; in the graphics paper (or, with a transparent background, left out) if the
; line mask's next bit (GRA SET LINE MASK, kept inverted) is clear.
line_px:
        ld      hl, #lskip
        ld      a, (hl)
        ld      (hl), #0
        or      a
        ret     nz
        ld      hl, #lmask_n
        rlc     (hl)
        jr      nc, plot_px     ; a 1 in the mask: the pen
        ld      a, (gra_back)   ; a 0: the graphics paper (an opaque
        or      a               ;   background) or nothing
        ret     nz
        ld      a, (gra_paper)
        jr      plot_ink
; Set pixel (lx0, ly0) to gra_pen in the SCR ACCESS write mode; points
; outside the graphics window are ignored. The upper ROM must be off.
plot_px:
        ld      a, (gra_pen)
plot_ink:                       ; A = pen, in the SCR ACCESS mode
        push    af
        ld      a, (gra_access)
        ld      b, a
        pop     af
plot_mode:                      ; A = pen, B = write mode (0 fill, 1 XOR, 2 AND, 3 OR)
        push    af
        ld      a, b
        ld      (plot_wm), a
        call    px_addr
        jr      c, pp_off
        pop     af
        call    pen_byte
        and     c
        ld      e, a            ; the pen's bits of this pixel
        ld      a, (plot_wm)
        or      a
        jr      z, pp_fill
        dec     a
        jr      z, pp_xor
        dec     a
        jr      z, pp_and
        ld      a, e            ; OR
        or      (hl)
        ld      (hl), a
        ret
pp_xor:
        ld      a, e
        xor     (hl)
        ld      (hl), a
        ret
pp_and:
        ld      a, c
        cpl
        or      e
        and     (hl)
        ld      (hl), a
        ret
pp_fill:
        ld      a, c
        cpl
        and     (hl)
        or      e
        ld      (hl), a
        ret
pp_off:
        pop     af
        ret

; ---- graphics origin, window, paper, write mode -----------------------------
; GRA SET ORIGIN: DE = x, HL = y in standard coordinates; the graphics cursor
; moves to the new origin. GRA GET ORIGIN: DE, HL.
gra_set_origin:
        ld      (org_x), de
        ld      (org_y), hl
gra_home:                       ; graphics cursor to the origin (keeps all)
        push    hl
        ld      hl, #0
        ld      (gra_x), hl
        ld      (gra_y), hl
        pop     hl
        ret
gra_get_origin:
        ld      de, (org_x)
        ld      hl, (org_y)
        ret

; carry set if HL < DE, both signed; keeps DE, HL
lt_s:
        ld      a, h
        xor     d
        jp      m, 1$           ; signs differ: HL is less if it is negative
        ld      a, l            ; the same sign: compare as unsigned
        sub     e
        ld      a, h
        sbc     a, d
        ret
1$:     ld      a, h
        rla
        ret
; DE, HL -> the smaller (signed) in DE, the larger in HL
sort_de_hl:
        call    lt_s
        ret     nc
        ex      de, hl
        ret
; HL = A + HL (keeps A)
add_hl_a:
        push    af
        add     a, l
        ld      l, a
        jr      nc, 1$
        inc     h
1$:     pop     af
        ret
; standard x in HL -> pixel x (arithmetic shift for the mode)
x_to_px:
        ld      a, (scr_mode)
        cp      #2
        ret     z
        sra     h
        rr      l
        or      a
        ret     nz
        sra     h
        rr      l
        ret
; pixel x in HL -> standard x
px_to_x:
        ld      a, (scr_mode)
        cp      #2
        ret     z
        add     hl, hl
        or      a
        ret     nz
        add     hl, hl
        ret
; DE = rightmost pixel x of the mode (160 << mode) - 1
max_x:
        push    af
        ld      a, (scr_mode)
        ld      de, #160
        or      a
        jr      z, 2$
1$:     sla     e
        rl      d
        dec     a
        jr      nz, 1$
2$:     dec     de
        pop     af
        ret
; HL clamped to 0..max x / 0..199
clamp_x:
        push    de
        call    max_x
        jr      clamp_go
clamp_y:
        push    de
        ld      de, #199
clamp_go:
        bit     7, h
        jr      z, 1$
        ld      hl, #0
1$:     call    lt_s
        jr      c, 2$
        ex      de, hl
2$:     pop     de
        ret
; A = pixels per byte - 1 (1, 3, 7)
ppb_mask:
        push    bc
        ld      a, (scr_mode)
        ld      b, a
        inc     b
        ld      a, #1
1$:     dec     b
        jr      z, 2$
        scf
        rla
        jr      1$
2$:     pop     bc
        ret
; graphics window = the whole screen (and the pixel masks of the mode)
gra_win_full:
        push    de
        push    hl
        ld      hl, #0
        ld      (gw_l), hl
        ld      (gw_b), hl
        call    max_x
        ld      (gw_r), de
        ld      hl, #199
        ld      (gw_t), hl
        pop     hl
        pop     de
        ret

; GRA WIN WIDTH: DE, HL = the edges in standard x coordinates, either order.
; The window is widened to whole screen bytes and clipped to the screen.
gra_win_width:
        push    af
        push    bc
        push    de
        push    hl
        call    sort_de_hl
        push    hl
        ex      de, hl
        call    x_to_px
        call    clamp_x
        call    ppb_mask
        cpl
        and     l
        ld      l, a
        ld      (gw_l), hl
        pop     hl
        call    x_to_px
        call    clamp_x
        call    ppb_mask
        or      l
        ld      l, a
        ld      (gw_r), hl
        jp      gra_done
; GRA WIN HEIGHT: DE, HL = the edges in standard y coordinates, either order.
gra_win_height:
        push    af
        push    bc
        push    de
        push    hl
        call    sort_de_hl
        sra     h
        rr      l
        call    clamp_y
        ld      (gw_t), hl
        ex      de, hl
        sra     h
        rr      l
        call    clamp_y
        ld      (gw_b), hl
        jp      gra_done
; GRA GET W WIDTH: DE = left, HL = right edge (standard x coordinates).
gra_get_w_width:
        push    af
        ld      hl, (gw_l)
        call    px_to_x
        ex      de, hl
        ld      hl, (gw_r)
        inc     hl
        call    px_to_x
        dec     hl
        pop     af
        ret
; GRA GET W HEIGHT: DE = top, HL = bottom edge (standard y coordinates):
; the even coordinate of the top line and the odd one of the bottom line,
; both inside the window.
gra_get_w_height:
        ld      hl, (gw_t)
        add     hl, hl
        ex      de, hl
        ld      hl, (gw_b)
        add     hl, hl
        inc     hl
        ret
; GRA SET PAPER / GRA GET PAPER: A = pen. GRA SET BACK: A <> 0 = characters
; written by GRA WR CHAR leave their background alone. SCR ACCESS: A = write
; mode of graphics plotting: 0 fill, 1 XOR, 2 AND, 3 OR.
gra_set_paper:
        call    pen_mask
        ld      (gra_paper), a
        ret
gra_get_paper:
        ld      a, (gra_paper)
        ret
gra_set_back:
        ld      (gra_back), a
        ret
scr_access:
        and     #3
        ld      (gra_access), a
        ret

; GRA CLEAR WINDOW: the graphics window in the graphics paper; the graphics
; cursor goes to the origin.
gra_clear_window:
        push    af
        push    bc
        push    de
        push    hl
        call    cur_hide
        call    rom_off
        ld      a, (gra_paper)
        call    pen_byte
        ld      (fill_pbf), a
        ld      hl, (gw_r)      ; bytes a line: width >> (mode + 1)
        ld      de, (gw_l)
        or      a
        sbc     hl, de
        inc     hl
        ld      a, (scr_mode)
        inc     a
        ld      b, a
1$:     srl     h
        rr      l
        djnz    1$
        ld      a, l
        ld      (wc_n), a
        ld      (lx0), de
        ld      hl, (gw_b)
        ld      (ly0), hl
gcw_line:
        call    px_raw          ; HL = first byte
        ld      a, (wc_n)
        ld      b, a
        ld      a, (fill_pbf)
        call    scr_fill
        ld      hl, (ly0)
        ld      de, (gw_t)
        or      a
        sbc     hl, de
        jr      z, gcw_done
        add     hl, de
        inc     hl
        ld      (ly0), hl
        jr      gcw_line
gcw_done:
        call    rom_restore
        call    cur_show
        call    gra_home
        jp      gra_done

; GRA WR CHAR: A = character, drawn with its top left pixel at the graphics
; cursor, the set pixels in the graphics pen (in the SCR ACCESS mode), the
; others in the graphics paper unless GRA SET BACK made it transparent; then
; the cursor moves right by one character width.
gra_wr_char:
        push    af
        push    bc
        push    de
        push    hl
        call    get_matrix
        ld      (wc_glyph), hl
        ld      de, (gra_x)
        ld      hl, (gra_y)
        call    user_px
        ld      (wc_x), de
        ld      (ly0), hl
        call    cur_hide
        call    rom_off
        ld      a, #8
        ld      (wc_n), a
wc_rowl:
        ld      hl, (wc_glyph)
        ld      a, (hl)
        inc     hl
        ld      (wc_glyph), hl
        ld      (wc_row), a
        ld      hl, (wc_x)
        ld      (lx0), hl
        ld      b, #8
wc_px:
        push    bc
        ld      hl, #wc_row
        sla     (hl)
        jr      nc, wc_bg
        ld      a, (gra_pen)
        call    plot_ink
        jr      wc_nx
wc_bg:
        ld      a, (gra_back)
        or      a
        jr      nz, wc_nx
        ld      a, (gra_paper)
        ld      b, #0
        call    plot_mode
wc_nx:
        ld      hl, (lx0)
        inc     hl
        ld      (lx0), hl
        pop     bc
        djnz    wc_px
        ld      hl, (ly0)
        dec     hl
        ld      (ly0), hl
        ld      hl, #wc_n
        dec     (hl)
        jr      nz, wc_rowl
        call    rom_restore
        call    cur_show
        ld      a, (scr_mode)   ; 8 pixels: 32, 16 or 8 user units
        ld      hl, #32
        or      a
        jr      z, 2$
1$:     srl     l
        dec     a
        jr      nz, 1$
2$:     ld      de, (gra_x)
        add     hl, de
        ld      (gra_x), hl
        jp      gra_done

; ---- GRA FILL -----------------------------------------------------------------
; GRA FILL: A = fill pen, HL = buffer, DE = its length in bytes. Fills the
; 4-connected area around the graphics cursor of pixels that are neither in
; the graphics pen nor in the fill pen, inside the graphics window. A span
; fill: the buffer holds the seeds still to do, 3 bytes each. Carry set if
; done, clear if the buffer ran out (the area may then be partly filled).
gra_fill:
        push    bc
        push    de
        push    hl
        ld      (fill_sp), hl
        ld      (fill_base), hl
        add     hl, de
        ld      (fill_end), hl
        call    pen_byte
        ld      (fill_pbf), a
        ld      a, (gra_pen)
        call    pen_byte
        ld      (fill_pbg), a
        xor     a
        ld      (fill_ovf), a
        call    mode_masks
        ld      de, (gra_x)
        ld      hl, (gra_y)
        call    user_px
        ld      (lx0), de
        ld      (ly0), hl
        call    cur_hide
        call    rom_off
        call    px_addr         ; the start must be inside the window
        jr      c, fl_done
        ld      a, (hl)         ; the start pixel's pen as a whole byte
        and     c
        ld      b, a
        push    de
        ld      d, #0
1$:     ld      a, d
        call    pen_byte
        ld      e, a
        and     c
        cp      b
        jr      z, 2$
        inc     d
        ld      a, d
        cp      #16
        jr      nz, 1$
2$:     ld      a, e
        ld      (fill_bgb), a
        pop     de
        call    ppb_mask
        inc     a
        ld      (fill_ppb), a
        ld      a, (ly0)
        call    f_push
fl_loop:
        call    f_pop
        jr      c, fl_done
        call    f_span
        jr      fl_loop
fl_done:
        call    rom_restore
        call    cur_show
        ld      a, (fill_ovf)
        cp      #1              ; carry set unless it ran out
        pop     hl
        pop     de
        pop     bc
        ret
; lmask, rmask: the leftmost and rightmost pixel masks of a byte
mode_masks:
        ld      a, (scr_mode)
        ld      hl, #px_masks
        call    add_hl_a
        ld      b, (hl)
        ld      hl, #px_rmasks
        call    add_hl_a
        ld      a, b
        ld      (lmask), a
        ld      a, (hl)
        ld      (rmask), a
        ret
px_rmasks:      .db     0x55, 0x11, 0x01
; HL, C -> the pixel to the right / left
px_next:
        ld      a, (rmask)
        cp      c
        jr      z, 1$
        srl     c
        ret
1$:     call    scr_inc
        ld      a, (lmask)
        ld      c, a
        ret
px_prev:
        ld      a, (lmask)
        cp      c
        jr      z, 1$
        sla     c
        ret
1$:     call    scr_dec
        ld      a, (rmask)
        ld      c, a
        ret
; Z set if the pixel at HL, C is a boundary (graphics pen or fill pen). Uses B.
f_test:
        ld      a, (hl)
        and     c
        ld      b, a
        ld      a, (fill_pbg)
        and     c
        cp      b
        ret     z
        ld      a, (fill_pbf)
        and     c
        cp      b
        ret
; the pixel at HL, C to the fill pen
f_set:
        ld      a, c
        cpl
        and     (hl)
        ld      b, a
        ld      a, (fill_pbf)
        and     c
        or      b
        ld      (hl), a
        ret
; push the seed x = DE, line = A (keeps BC, DE, HL)
f_push:
        push    hl
        push    af
        ld      hl, (fill_sp)
        inc     hl
        inc     hl
        inc     hl
        push    de
        ex      de, hl
        ld      hl, (fill_end)
        or      a
        sbc     hl, de          ; carry if past the end
        ex      de, hl
        pop     de
        jr      c, fp_ovf
        ld      (fill_sp), hl
        pop     af
        dec     hl
        ld      (hl), a
        dec     hl
        ld      (hl), d
        dec     hl
        ld      (hl), e
        pop     hl
        ret
fp_ovf:
        ld      a, #1
        ld      (fill_ovf), a
        pop     af
        pop     hl
        ret
; pop a seed: DE = x, A = line; carry set if there is none
f_pop:
        ld      hl, (fill_sp)
        ld      de, (fill_base)
        or      a
        sbc     hl, de
        scf
        ret     z
        add     hl, de
        dec     hl
        ld      a, (hl)
        dec     hl
        ld      d, (hl)
        dec     hl
        ld      e, (hl)
        ld      (fill_sp), hl
        or      a
        ret
; fill the span through seed DE, line A, and seed the lines above and below.
; Bytes wholly in the background pen (fill_bgb) are taken a byte at a time.
; HL, C = the pixel; DE counts pixels to the window edge.
f_span:
        ld      (fill_y), a
        ld      (lx0), de
        ld      l, a
        ld      h, #0
        ld      (ly0), hl
        call    px_addr
        ret     c
        call    f_test
        ret     z
        push    hl
        ld      hl, (lx0)       ; DE = pixels left of x in the window
        ld      de, (gw_l)
        or      a
        sbc     hl, de
        ex      de, hl
        pop     hl
fs_left:
        ld      a, d
        or      e
        jr      z, fs_lstop
        ld      a, (lmask)      ; at a byte start with the byte before all
        cp      c               ; background: step over it
        jr      nz, fs_lslow
        call    scr_dec
        ld      a, (fill_bgb)
        cp      (hl)
        call    scr_inc
        jr      nz, fs_lslow
        call    scr_dec
        ld      a, (fill_ppb)
        ld      b, a
        ld      a, e
        sub     b
        ld      e, a
        jr      nc, fs_left
        dec     d
        jr      fs_left
fs_lslow:
        push    hl
        push    bc
        call    px_prev
        call    f_test
        jr      z, fs_lback
        pop     af
        pop     af
        dec     de
        jr      fs_left
fs_lback:
        pop     bc
        pop     hl
fs_lstop:
        push    hl
        ld      hl, (gw_l)
        add     hl, de
        ld      (fill_xl), hl
        ex      de, hl          ; DE = pixels right of x in the window
        ld      hl, (gw_r)
        or      a
        sbc     hl, de
        ex      de, hl
        pop     hl
fs_right:
        ld      a, (lmask)
        cp      c
        jr      nz, fs_rslow
        ld      a, (fill_bgb)
        cp      (hl)
        jr      nz, fs_rslow
        ld      a, (fill_ppb)
        ld      b, a
fr_byte:                        ; a background byte: fill it whole
        ld      a, (fill_pbf)
        ld      (hl), a
        ld      a, d
        or      a
        jr      nz, 1$
        ld      a, e
        cp      b
        jr      c, fr_last      ; the window ends in this byte
1$:     ld      a, e
        sub     b
        ld      e, a
        jr      nc, 2$
        dec     d
2$:     call    scr_inc
        ld      a, (fill_bgb)
        cp      (hl)
        jr      z, fr_byte
        call    scr_dec         ; back to the last pixel filled
        ld      a, (rmask)
        ld      c, a
        inc     de
        jr      fs_rnext
fr_last:
        ld      de, #0
        jr      fs_rstop
fs_rslow:
        call    f_set
fs_rnext:
        ld      a, d
        or      e
        jr      z, fs_rstop
        push    hl
        push    bc
        call    px_next
        call    f_test
        jr      z, fs_rback
        pop     af
        pop     af
        dec     de
        jr      fs_right
fs_rback:
        pop     bc
        pop     hl
fs_rstop:
        ld      hl, (gw_r)
        or      a
        sbc     hl, de
        ld      (fill_xr), hl
        ld      a, (fill_y)
        inc     a
        call    f_scan
        ld      a, (fill_y)
        dec     a
; seed every run of fillable pixels from fill_xl to fill_xr on line A
f_scan:
        cp      #200
        ret     nc
        ld      l, a
        ld      h, #0
        ld      (ly0), hl
        ld      de, (fill_xl)
        ld      (lx0), de
        call    px_addr
        ret     c
        push    hl
        ld      hl, (fill_xr)   ; DE = pixels after this one
        or      a
        sbc     hl, de
        ex      de, hl
        pop     hl
        xor     a
        ld      (fill_run), a
fsc_loop:
        ld      a, (lmask)      ; a whole byte within the span?
        cp      c
        jr      nz, fsc_slow
        ld      a, (fill_ppb)
        dec     a
        ld      b, a
        ld      a, d
        or      a
        jr      nz, 1$
        ld      a, e
        cp      b
        jr      c, fsc_slow
1$:     ld      a, (fill_bgb)   ; all background: fillable
        cp      (hl)
        jr      z, fsc_fast
        ld      a, (fill_pbf)   ; all fill pen or all graphics pen: boundary
        cp      (hl)
        jr      z, fsc_wall
        ld      a, (fill_pbg)
        cp      (hl)
        jr      nz, fsc_slow
fsc_wall:
        xor     a
        ld      (fill_run), a
        ld      a, e
        sub     b
        ld      e, a
        jr      nc, 2$
        dec     d
2$:     ld      a, d
        or      e
        ret     z
        dec     de
        call    scr_inc
        jr      fsc_loop
fsc_fast:
        call    fsc_seed
fsc_byte:                       ; B = pixels per byte - 1
        ld      a, e            ; to the byte's last pixel
        sub     b
        ld      e, a
        jr      nc, 1$
        dec     d
1$:     ld      a, d
        or      e
        ret     z               ; the span ends here
        dec     de
        call    scr_inc         ; the next byte's first pixel
        ld      a, (fill_bgb)
        cp      (hl)
        jr      nz, fsc_loop
        ld      a, d
        or      a
        jr      nz, fsc_byte
        ld      a, e
        cp      b
        jr      nc, fsc_byte
        jr      fsc_loop
fsc_slow:
        call    f_test
        jr      z, fsc_b
        call    fsc_seed
        jr      fsc_n
fsc_b:
        xor     a
        ld      (fill_run), a
fsc_n:
        ld      a, d
        or      e
        ret     z
        call    px_next
        dec     de
        jr      fsc_loop
; a fillable pixel: seed it if it starts a run (x = fill_xr - DE)
fsc_seed:
        ld      a, (fill_run)
        or      a
        ret     nz
        inc     a
        ld      (fill_run), a
        push    hl
        push    de
        ld      hl, (fill_xr)
        or      a
        sbc     hl, de
        ex      de, hl
        ld      a, (ly0)
        call    f_push
        pop     de
        pop     hl
        ret

; ---- character matrices -------------------------------------------------------
; A = character -> HL = its 8 bytes (the user table if it covers A, else the
; font); carry set if user defined. Keeps BC, DE.
get_matrix:
        push    de
        ld      e, a
        ld      a, (mtab_on)
        or      a
        jr      z, gm_rom
        ld      a, (mtab_first)
        ld      d, a
        ld      a, e
        sub     d
        jr      c, gm_rom
        call    a_times8
        ld      de, (mtab_ptr)
        add     hl, de
        pop     de
        scf
        ret
gm_rom:
        ld      a, e
        pop     de
        call    font_glyph
        or      a
        ret
; A = a character -> HL = its 8 rows in the font, or drawn into gl_buf for
; 128-159 (blocks and lines, not stored). Keeps A, BC, DE.
font_glyph:
        push    de
        push    af
        cp      #128
        jr      c, 1$
        cp      #160
        jr      c, 2$
        sub     #32
1$:     call    a_times8
        ld      de, #font
        add     hl, de
        pop     af
        pop     de
        ret
2$:     push    bc
        ld      hl, #gl_buf
        sub     #128
        ld      c, a
        cp      #16
        jr      nc, 3$
        call    gl_quad         ; 2 x 2 blocks
        ld      b, #4
        call    gl_fill
        rr      c
        rr      c
        call    gl_quad
        ld      b, #4
        call    gl_fill
        jr      6$
3$:     xor     a               ; lines from the centre
        bit     0, c
        jr      z, 4$
        ld      a, #0x18
4$:     ld      b, #3
        call    gl_fill
        ld      a, #0x18
        bit     1, c
        jr      z, 5$
        or      #0x07
5$:     bit     3, c
        jr      z, 7$
        or      #0xE0
7$:     ld      b, #2
        call    gl_fill
        xor     a
        bit     2, c
        jr      z, 8$
        ld      a, #0x18
8$:     ld      b, #3
        call    gl_fill
6$:     pop     bc
        ld      hl, #gl_buf
        pop     af
        pop     de
        ret
gl_quad:
        xor     a
        bit     0, c
        jr      z, 1$
        or      #0xF0
1$:     bit     1, c
        ret     z
        or      #0x0F
        ret
gl_fill:
        ld      (hl), a
        inc     hl
        djnz    gl_fill
        ret
a_times8:
        ld      l, a
        ld      h, #0
        add     hl, hl
        add     hl, hl
        add     hl, hl
        ret
; TXT GET MATRIX: A = character -> HL = its matrix, carry set if user defined.
txt_get_matrix:
        jp      get_matrix
; TXT SET MATRIX: A = character, HL = 8 bytes. Copied into the user table if
; the character is user definable (carry set), else nothing (carry clear).
txt_set_matrix:
        push    bc
        push    de
        push    hl
        call    get_matrix
        pop     de
        jr      nc, tsx_out
        ex      de, hl
        ld      bc, #8
        ldir
        scf
tsx_out:
        pop     de
        pop     bc
        ret
; TXT SET M TABLE: DE = first user definable character (D <> 0: none), HL =
; the table, (256 - first) * 8 bytes, filled with the current matrices.
; Exit: carry set if there was a table before, then A = its first character
; and HL = its address.
txt_set_m_table:
        push    bc
        ld      a, (mtab_on)
        ld      c, a
        ld      a, (mtab_first)
        ld      b, a
        push    bc
        ld      bc, (mtab_ptr)
        push    bc
        ld      a, d
        or      a
        jr      nz, tsm_none
        push    de
        push    hl
        ld      a, e
tsm_copy:
        push    af
        push    hl
        call    get_matrix
        pop     de
        ld      bc, #8
        ldir
        ex      de, hl
        pop     af
        inc     a
        jr      nz, tsm_copy
        pop     hl
        pop     de
        ld      (mtab_ptr), hl
        ld      a, e
        ld      (mtab_first), a
        ld      a, #1
        jr      tsm_set
tsm_none:
        xor     a
tsm_set:
        ld      (mtab_on), a
        pop     hl
        pop     bc
        ld      a, c
        rrca
        ld      a, b
        pop     bc
        ret
; TXT GET M TABLE: carry set if there is a user table, A = first character,
; HL = its address.
txt_get_m_table:
        ld      a, (mtab_on)
        rrca
        ld      hl, (mtab_ptr)
        ld      a, (mtab_first)
        ret

; ---- text streams ---------------------------------------------------------------
; TXT STR SELECT: A = stream 0..7 -> A = the stream selected before. Each
; stream keeps its own cursor, pen, paper, window, cursor flags, graphic
; character mode and background mode.
txt_str_select:
        push    bc
        push    de
        push    hl
        and     #7
        ld      c, a
        ld      a, (str_cur)
        cp      c
        jr      z, tss_out
        call    cur_hide
        push    af
        push    bc
        call    str_slot
        ex      de, hl
        ld      hl, #cur_x
        ld      bc, #STR_SIZE
        ldir
        pop     bc
        ld      a, c
        ld      (str_cur), a
        call    str_slot
        ld      de, #cur_x
        ld      bc, #STR_SIZE
        ldir
        call    txt_colours
        call    win_derive
        call    cur_show
        pop     af
tss_out:
        pop     hl
        pop     de
        pop     bc
        ret
; TXT SWAP STREAMS: B, C = two streams whose states (pens, windows, cursors,
; flags) change places; the selected stream stays selected. AF, BC, DE, HL
; corrupt.
txt_swap_streams:
        call    cur_hide
        push    bc
        ld      a, (str_cur)    ; the live state into its save area
        call    str_slot
        ex      de, hl
        ld      hl, #cur_x
        ld      bc, #STR_SIZE
        ldir
        pop     bc
        ld      a, b
        and     #7
        call    str_slot
        ex      de, hl          ; DE = stream B's area
        ld      a, c
        and     #7
        call    str_slot        ; HL = stream C's area
        ld      b, #STR_SIZE
1$:     ld      a, (de)
        ld      c, (hl)
        ld      (hl), a
        ld      a, c
        ld      (de), a
        inc     hl
        inc     de
        djnz    1$
        ld      a, (str_cur)    ; and back from the selected one's
        call    str_slot
        ld      de, #cur_x
        ld      bc, #STR_SIZE
        ldir
        call    txt_colours
        call    win_derive
        jp      cur_show

str_slot:                       ; A = stream -> HL = its save area
        push    de
        ld      l, a
        ld      h, #0
        ld      d, h
        ld      e, l
        add     hl, hl
        add     hl, hl
        add     hl, de
        add     hl, hl
        add     hl, de
        ld      de, #str_save
        add     hl, de
        pop     de
        ret
str_init_all:                   ; every stream's save area = the live state
        ld      de, #str_save
        ld      b, #8
1$:     push    bc
        ld      hl, #cur_x
        ld      bc, #STR_SIZE
        ldir
        pop     bc
        djnz    1$
        ret
str_reset_all:                  ; every saved window = the screen, cursor home
        ld      hl, #str_save
        ld      b, #8
        ld      a, (scr_cols)
        dec     a
        ld      c, a
1$:     ld      (hl), #0        ; cursor
        inc     hl
        ld      (hl), #0
        inc     hl
        inc     hl
        inc     hl
        ld      (hl), #0        ; window
        inc     hl
        ld      (hl), c
        inc     hl
        ld      (hl), #0
        inc     hl
        ld      (hl), #24
        inc     hl
        inc     hl
        inc     hl
        inc     hl
        djnz    1$
        ret
; TXT SET GRAPHIC: A <> 0 = characters go to the graphics cursor (GRA WR
; CHAR), control codes included. TXT SET BACK: A <> 0 = text background
; transparent.
txt_set_graphic:
        ld      (txt_graphic), a
        ret
txt_set_back:
        ld      (txt_back), a
        ret

; ---- flashing inks ------------------------------------------------------------------
; SCR SET INK: A = ink, B, C = its two colours. SCR SET BORDER: B, C. The
; interrupt swaps between the first and the second colours of every ink
; (SCR SET FLASHING: H, L = how long each shows, in 1/50 s, 0 = 256).
scr_set_ink:
        push    af
        push    bc
        push    hl
        and     #15
        jr      set_ink_n
scr_set_border:
        push    af
        push    bc
        push    hl
        ld      a, #16
set_ink_n:
        ld      hl, #ink_c1
        call    add_hl_a
        ld      (hl), b
        ld      hl, #ink_c2
        call    add_hl_a
        ld      (hl), c
        ld      c, a
        ld_a_iff2               ; P/V = interrupts enabled
        di
        push    af
        ld      a, c
        call    write_ink
        pop     af
        jp      po, 1$
        ei
1$:     pop     hl
        pop     bc
        pop     af
        ret
; ink A (16 = border) to the gate array in the current phase; with
; interrupts off (or from the interrupt). Uses BC, HL.
write_ink:
        ld      c, a
        ld      hl, #ink_c1
        ld      a, (flash_phase)
        or      a
        jr      z, 1$
        ld      hl, #ink_c2
1$:     ld      a, c
        call    add_hl_a
        ld      a, (hl)
        cp      #27
        jr      c, 2$
        xor     a
2$:     ld      hl, #hw_colours
        call    add_hl_a
        ld      a, (hl)
        or      #0x40
        ld      b, #0x7F
        out     (c), c          ; select the ink (16: the border)
        out     (c), a
        ret
; SCR GET INK: A = ink -> B, C = its colours. SCR GET BORDER: B, C.
scr_get_ink:
        and     #15
        jr      get_ink_n
scr_get_border:
        ld      a, #16
get_ink_n:
        push    hl
        ld      hl, #ink_c1
        call    add_hl_a
        ld      b, (hl)
        ld      hl, #ink_c2
        call    add_hl_a
        ld      c, (hl)
        pop     hl
        ret
; SCR SET FLASHING: H, L = periods. SCR GET FLASHING: H, L.
scr_set_flashing:
        ld      (flash_per), hl
        ret
scr_get_flashing:
        ld      hl, (flash_per)
        ret
; interrupt, 50 Hz: count the phase down, then show the other colours
flash_tick:
        ld      hl, #flash_count
        dec     (hl)
        ret     nz
        ld      a, (flash_phase)
        xor     #1
        ld      (flash_phase), a
        ld      hl, #flash_per + 1      ; phase 0: the first period (H)
        or      a
        jr      z, 2$
        dec     hl                      ; phase 1: the second (L)
2$:     ld      a, (hl)
        ld      (flash_count), a
        ld      a, #16
3$:     push    af
        call    write_ink
        pop     af
        dec     a
        jp      p, 3$
        ret
default_inks:                   ; documented start-up colours of inks 0-15
        .db     1, 1, 24, 24, 20, 20, 6, 6, 26, 26, 0, 0, 2, 2, 8, 8
        .db     10, 10, 12, 12, 14, 14, 16, 16, 18, 18, 22, 22, 24, 1, 16, 11

; ---- documented entries with simple state ---------------------------------------
; A = pen -> A masked to the pens of the current mode. Keeps BC, DE, HL.
pen_mask:
        push    hl
        push    bc
        ld      c, a
        ld      a, (scr_mode)
        ld      hl, #pen_masks
        call    add_hl_a
        ld      a, c
        and     (hl)
        pop     bc
        pop     hl
        ret
pen_masks:      .db     15, 3, 1
; KM INITIALISE: empty the buffers, default repeat delays, locks off.
km_initialise:
        call    km_flush
        call    km_tables_init
        push    hl
        ld      hl, #0x1E02     ; start-up delay 30, repeat every 2 scans
        ld      (km_delay), hl
        ld      hl, #0
        ld      (km_locks), hl
        pop     hl
        ret
; KM WAIT KEY: like KM WAIT CHAR, but (as KM READ KEY) a character put back
; by KM CHAR RETURN is left for KM READ CHAR.
km_wait_key:
        call    krc_buf
        jr      nc, km_wait_key
        jp      hit_clear
; KM CHAR RETURN: A = character for the next KM READ CHAR / WAIT CHAR.
km_char_return:
        ld      (kret_c), a
        push    af
        ld      a, #1
        ld      (kret), a
        pop     af
        ret
; KM SET DELAY: H = start-up delay, L = repeat period. KM GET DELAY.
km_set_delay:
        ld      (km_delay), hl
        ret
km_get_delay:
        ld      hl, (km_delay)
        ret
; KM SET LOCKS: H = caps lock, L = shift lock. KM GET STATE returns them.
km_set_locks:
        ld      (km_locks), hl
        ret
km_get_state:
        ld      hl, (km_locks)
        ret
; TXT VDU ENABLE / DISABLE: whether TXT OUTPUT prints characters (and obeys
; the control codes marked in the control code table; control codes 6 and
; 21 do the same).
txt_vdu_enable:
        xor     a
        ld      (vdu_off), a
        ret
txt_vdu_disable:
        ld      a, #1
        ld      (vdu_off), a
        ret
; TXT GET BACK: A = 0 opaque, else transparent.
txt_get_back:
        ld      a, (txt_back)
        ret
; TXT ASK STATE: A bit 0 = cursor disabled, bit 1 = cursor off, bit 7 = VDU
; disabled.
txt_ask_state:
        push    bc
        ld      a, (cur_flags)
        ld      c, #0
        bit     1, a
        jr      z, 1$
        set     0, c
1$:     bit     0, a
        jr      z, 2$
        set     1, c
2$:     ld      a, (vdu_off)
        or      a
        jr      z, 3$
        set     7, c
3$:     ld      a, c
        pop     bc
        ret
; TXT VALIDATE: H, L = logical column, row -> moved into the window as
; printing a character there would; carry set if no scroll is needed, else
; carry clear and B = &FF (roll up) or 0 (roll down).
txt_validate:
        push    de
        ld      a, (win_l)
        ld      e, a
        ld      a, (win_r)
        sub     e
        inc     a
        ld      d, a            ; D = width
        ld      a, (win_t)
        ld      b, a
        ld      a, (win_b)
        sub     b
        inc     a
        ld      e, a            ; E = height
        ld      a, h
        dec     a
        cp      d
        jr      c, 3$           ; 1 <= column <= width
        ld      a, h
        or      a
        jp      m, 2$
        jr      z, 2$
        ld      h, #1           ; past the right edge: next line
        inc     l
        jr      3$
2$:     ld      h, d            ; past the left edge: end of the line above
        dec     l
3$:     ld      a, l
        dec     a
        cp      e
        jr      c, 5$
        ld      a, l
        or      a
        jp      m, 4$
        jr      z, 4$
        ld      l, e            ; below the window
        ld      b, #0xFF
        pop     de
        or      a
        ret
4$:     ld      l, #1           ; above the window
        ld      b, #0
        pop     de
        or      a
        ret
5$:     pop     de
        scf
        ret
; SCR GET LOCATION: A = screen base, HL = offset.
scr_get_location:
        ld      a, (scr_base)
        ld      hl, (scr_off)
        ret
; SCR CLEAR / SCR MODE CLEAR: the whole screen in ink 0.
scr_clear:
        push    af
        push    bc
        push    de
        push    hl
        call    cur_hide
        call    scr_off_zero
        ld      a, (scr_base)
        ld      h, a
        ld      l, #0
        ld      d, a
        ld      e, #1
        ld      bc, #0x3FFF
        ld      (hl), #0
        ldir
        call    cur_show
        jp      txt_pop
; SCR CHAR LIMITS: B = last column, C = last row (physical).
scr_char_limits:
        ld      a, (scr_cols)
        dec     a
        ld      b, a
        ld      c, #24
        ret
; SCR CHAR POSITION: H = column, L = row (physical) -> HL = screen address
; of the cell's top-left byte, B = bytes across a character.
scr_char_position:
        push    de
        ld      a, (scr_bpc)
        ld      b, a
        ld      a, h
        push    af
        call    row_x80
        pop     af
        ld      d, b
1$:     srl     d
        jr      z, 2$
        add     a, a
        jr      1$
2$:     ld      e, a
        ld      d, #0
        add     hl, de
        pop     de
        xor     a
        jp      scr_place
; HL = L * 80 (L < 32). Uses DE.
row_x80:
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
        ret
; SCR DOT POSITION: DE = pixel x, HL = pixel line from the bottom (0..199)
; -> HL = screen address, C = the pixel's bit mask, B = pixels a byte - 1.
scr_dot_position:
        ld      a, #199
        sub     l
        ld      c, a            ; line from the top
        and     #7
        ld      (scr_tmp), a    ; the pixel line in its character row
        ld      a, c
        rrca
        rrca
        rrca
        and     #0x1F
        ld      l, a
        push    de
        call    row_x80
        pop     de
        ld      a, (scr_mode)
        push    hl
        ld      hl, #dot_last
        call    add_hl_a
        ld      b, (hl)         ; pixels a byte - 1
        ld      hl, #dot_first
        call    add_hl_a
        ld      c, (hl)         ; mask of the left pixel
        pop     hl
        ld      a, e
        and     b
        jr      z, 2$
1$:     srl     c
        dec     a
        jr      nz, 1$
2$:     ld      a, (scr_mode)
        inc     a
3$:     srl     d
        rr      e
        dec     a
        jr      nz, 3$
        add     hl, de
        ld      a, (scr_tmp)
        jp      scr_place
dot_last:       .db     1, 3, 7
dot_first:      .db     0xAA, 0x88, 0x80
; SCR NEXT BYTE / PREV BYTE: the byte to the right / left on the same pixel
; line (wrapping within the line's 2 KiB block).
scr_next_byte:
        inc     hl
        ld      a, h
        and     #7
        or      l
        ret     nz
        ld      a, h
        sub     #8
        ld      h, a
        ret
scr_prev_byte:
        ld      a, h
        and     #7
        or      l
        jr      nz, 1$
        ld      a, h
        add     a, #8
        ld      h, a
1$:     dec     hl
        ret
; SCR NEXT LINE / PREV LINE: the byte below / above (with the screen's
; base and offset: a character row is 80 bytes on, within the 2 KiB block).
scr_next_line:
        ld      a, h
        add     a, #8
        ld      h, a
        and     #0x38
        ret     nz              ; the same character row
        ld      a, h
        sub     #0x40           ; line 0 again, the next row
        ld      h, a
        ld      a, l
        add     a, #0x50
        ld      l, a
        ret     nc
        jp      scr_carry
scr_prev_line:
        ld      a, h
        sub     #8
        ld      h, a
        and     #0x38
        cp      #0x38
        ret     nz
        ld      a, h            ; line 7 again, the row above
        add     a, #0x40
        ld      h, a
        ld      a, l
        sub     #0x50
        ld      l, a
        ret     nc
        ld      a, h
        and     #7
        jr      nz, 1$
        ld      a, h
        add     a, #8
        ld      h, a
1$:     dec     h
        ret
; SCR INK DECODE: A = screen byte -> A = pen of its leftmost pixel.
scr_ink_decode:
        push    bc
        ld      c, a
        ld      b, #0
        bit     7, c
        jr      z, 1$
        set     0, b
1$:     ld      a, (scr_mode)
        cp      #2
        jr      z, 9$
        bit     3, c
        jr      z, 2$
        set     1, b
2$:     or      a
        jr      nz, 9$
        bit     5, c
        jr      z, 3$
        set     2, b
3$:     bit     1, c
        jr      z, 9$
        set     3, b
9$:     ld      a, b
        pop     bc
        ret
; Cassette entries without a cassette: no file is ever open, so they report
; error &0E (not open) with carry and Z clear.
cas_not_open:
        ld      a, #0x0E
        or      a
        ret
; KL TIME SET: DEHL = the new time.
kl_time_set:
        di
        ld      (time), hl
        ld      (time + 2), de
        ei
        ret
; KL BANK SWITCH: A = RAM configuration (0-7) -> A = the previous one.
kl_bank_switch:
        push    bc
        and     #7
        ld      c, a
        ld      a, (bank_cfg)
        push    af
        ld      a, c
        ld      (bank_cfg), a
        or      #0xC0
        ld      b, #0x7F
        out     (c), a
        pop     af
        pop     bc
        ret
; MC SCREEN OFFSET: A = base, HL = offset, to the CRTC only.
mc_screen_offset:
        push    af
        push    bc
        push    hl
        rrca
        rrca
        and     #0x30
        ld      c, a
        ld      a, h
        rrca
        and     #0x03
        or      c
        ld      bc, #0xBC0C
        out     (c), c
        inc     b
        out     (c), a
        srl     h
        rr      l
        ld      bc, #0xBC0D
        out     (c), c
        inc     b
        out     (c), l
        pop     hl
        pop     bc
        pop     af
        ret
; MC CLEAR INKS: DE = border colour, then one colour for every ink (hardware
; colour numbers), straight to the gate array.
mc_clear_inks:
        push    af
        push    bc
        push    de
        ld      b, #0x7F
        ld      a, #0x10        ; border
        out     (c), a
        ld      a, (de)
        or      #0x40
        out     (c), a
        inc     de
        ld      a, (de)
        or      #0x40
        ld      e, a
        ld      d, #0
1$:     out     (c), d
        out     (c), e
        inc     d
        bit     4, d
        jr      z, 1$
        pop     de
        pop     bc
        pop     af
        ret
; MC SOUND REGISTER: A = register, C = value.
mc_sound_register:
        push    af
        push    bc
        ld      b, c
        ld      c, a
        ld      a, b
        call    psg_write
        pop     bc
        pop     af
        ret

; ---- miscellaneous -------------------------------------------------------------------
; MC WAIT FLYBACK: wait for the frame flyback (PPI port B bit 0).
mc_wait_flyback:
        push    af
        push    bc
        ld      b, #0xF5
1$:     in      a, (c)
        rra
        jr      nc, 1$
        pop     bc
        pop     af
        ret
; KM GET JOYSTICK: H = joystick 0, L = joystick 1, A = H: bits 0 up, 1 down,
; 2 left, 3 right, 4 fire 2, 5 fire 1 (matrix columns 9 and 6).
km_get_joystick:
        ld      a, (key_now + 6)
        cpl
        and     #0x3F
        ld      l, a
        ld      a, (key_now + 9)
        cpl
        and     #0x3F
        ld      h, a
        ret
; KM FLUSH (and KM RESET, KM INITIALISE): empty the key buffer and forget
; the taps KM TEST KEY has not reported.
km_flush:
        push    af
        push    bc
        push    hl
        ld_a_iff2               ; P/V = interrupts enabled
        push    af
        di
        ld      a, (kb_tail)
        ld      (kb_head), a
        xor     a
        ld      (kpend), a
        ld      (kret), a
        pop     af
        jp      po, 1$
        ei
1$:     pop     hl
        pop     bc
        pop     af
; Forget the taps KM TEST KEY has not reported. Keeps every register.
hit_clear:
        push    af
        push    bc
        push    hl
        ld_a_iff2               ; P/V = interrupts enabled
        push    af
        di
        ld      hl, #key_hit
        ld      b, #10
        xor     a
1$:     ld      (hl), a
        inc     hl
        djnz    1$
        pop     af
        jp      po, 2$
        ei
2$:     pop     hl
        pop     bc
        pop     af
        ret
; SOUND HOLD: stop all sound where it is; carry set if any was playing.
sound_hold:
        push    bc
        push    de
        push    hl
        push    ix
        di
        ld      a, #1
        ld      (snd_held), a
        ld      ix, #snd_ch
        ld      b, #3
        ld      e, #0
1$:     ld      a, C_ACT(ix)
        or      e
        ld      e, a
        ld      a, C_NUM(ix)
        add     a, #8
        ld      c, a
        xor     a
        call    psg_write
        push    de
        ld      de, #CH_SIZE
        add     ix, de
        pop     de
        djnz    1$
        ei
        ld      a, e
        or      a
        jp      z, snd_pop
        scf
        jp      snd_pop
; SOUND CONTINUE: carry on with the sounds held.
sound_continue:
        push    bc
        push    de
        push    hl
        push    ix
        di
        xor     a
        ld      (snd_held), a
        ld      ix, #snd_ch
        ld      b, #3
1$:     ld      a, C_ACT(ix)
        or      a
        jr      z, 2$
        ld      a, C_NUM(ix)
        add     a, #8
        ld      c, a
        ld      a, C_VOL(ix)
        call    psg_write
2$:     ld      de, #CH_SIZE
        add     ix, de
        djnz    1$
        ei
        jp      snd_pop

; ---- resets and machine-level entries -----------------------------------------
; SCR RESET: the documented start-up inks and border (inks 14 and 15
; flash), flashing periods 10/50 s, graphics write mode fill.
scr_reset:
        push    af
        push    bc
        push    de
        push    hl
        ld      hl, #0x0A0A
        ld      (flash_per), hl
        ld      a, #10
        ld      (flash_count), a
        xor     a
        ld      (gra_access), a
        ld      bc, #0x0101     ; border: firmware colour 1
        call    scr_set_border
        ld      hl, #default_inks
1$:     ld      b, (hl)
        inc     hl
        ld      c, (hl)
        inc     hl
        call    scr_set_ink
        inc     a
        cp      #16
        jr      nz, 1$
        jp      txt_pop
; SCR INITIALISE: SCR RESET, then mode 1 (which clears the screen).
scr_initialise:
        call    scr_reset
        push    af
        ld      a, #0xC0        ; the screen at &C000 again
        ld      (scr_base), a
        ld      a, #1
        call    scr_set_mode
        pop     af
        ret
; TXT INITIALISE: TXT RESET, and every stream back to pen 1, paper 0, the
; whole screen, cursor home and off, roll count 0, stream 0 selected, no
; user matrix table.
txt_initialise:
        call    txt_reset
        push    af
        push    bc
        push    de
        push    hl
        call    cur_hide
        ld      hl, #roll_tab
        ld      b, #8
1$:     ld      (hl), #0
        inc     hl
        djnz    1$
        xor     a
        ld      (str_cur), a
        ld      (mtab_on), a
        ld      (txt_paper), a
        ld      (txt_graphic), a
        ld      (txt_back), a
        inc     a
        ld      (txt_pen), a
        ld      (cur_flags), a
        call    win_full
        call    cc_home
        call    txt_colours
        call    str_init_all
        jp      txt_pop
; TXT INVERSE: swap the pen and paper of the current stream.
txt_inverse:
        push    af
        push    bc
        push    de
        push    hl
        call    cur_hide
        call    cc_swap
        call    cur_show
        jp      txt_pop
; GRA INITIALISE: origin 0,0, cursor there, whole-screen window, pen 1,
; paper 0, opaque background. GRA RESET: opaque background.
gra_initialise:
        push    af
        push    hl
        ld      hl, #0
        ld      (org_x), hl
        ld      (org_y), hl
        ld      a, #1
        ld      (gra_pen), a
        xor     a
        ld      (gra_paper), a
        call    gra_home
        call    gra_win_full
        pop     hl
        pop     af
gra_reset:
        push    af
        xor     a
        ld      (gra_back), a
        pop     af
        ret
; KM ARM BREAK: DE = the break routine, C = its ROM: the break event (an
; express synchronous event) is set up and break is armed. KM DISARM BREAK:
; disarmed. KM BREAK EVENT (also when ESC is typed with break armed): if
; armed, disarm, put the break marker &EF in the key buffer and kick the
; event.
km_arm_break:
        push    af
        push    bc
        push    de
        push    hl
        ld      hl, #brk_block
        ld      b, #0x40
        call    kl_init_event
        ld      a, #1
        jr      kab_set
km_disarm_break:
        push    af
        push    bc
        push    de
        push    hl
        xor     a
kab_set:
        ld      (brk_armed), a
        jp      txt_pop
km_break_event:
        push    af
        push    bc
        push    de
        push    hl
        ld      hl, #brk_armed
        ld      a, (hl)
        or      a
        jp      z, txt_pop
        ld      (hl), #0
        ld      e, #0xEF
        call    kb_put
        ld      hl, #brk_block
        call    kl_event
        jp      txt_pop
; CAS INITIALISE, CAS NOISY: there is no cassette; nothing to do. CAS START
; MOTOR / CAS STOP MOTOR: carry set, A = the previous motor state (off).
cas_none:
        ret
; MC JUMP RESTORE: put every jumpblock entry back.
mc_jump_restore:
        push    af
        push    bc
        push    de
        push    hl
        call    install_jumpblock
        jp      txt_pop
; MC SET MODE: A = mode, set in the gate array only (no clearing, the
; firmware's own mode is unchanged).
mc_set_mode:
        push    af
        push    bc
        and     #3
        ld      b, a
        ld      a, (ga_config)
        and     #0xFC
        or      b
        call    set_config
        pop     bc
        pop     af
        ret
; MC SET INKS: DE = 17 hardware colour numbers, the border first, then inks
; 0-15, straight to the gate array.
mc_set_inks:
        push    af
        push    bc
        push    de
        push    hl
        ex      de, hl
        ld_a_iff2
        di
        push    af
        ld      c, #0x10
        call    mi_one
        ld      c, #0
1$:     call    mi_one
        inc     c
        ld      a, c
        cp      #16
        jr      nz, 1$
        pop     af
        jp      po, 2$
        ei
2$:     jp      txt_pop
mi_one:
        ld      a, (hl)
        inc     hl
        and     #0x1F
        or      #0x40
        ld      b, #0x7F
        out     (c), c
        out     (c), a
        ret

; TXT WRITE CHAR (indirection): A = character, H = physical column, L =
; physical row (from 0): draw it there in the pen and paper of the current
; stream; the cursor does not move.
txt_write_char_ind:
        ld      bc, (cur_x)     ; C = column, B = row
        push    bc
        ld      c, a
        ld      a, h
        ld      (cur_x), a
        ld      a, l
        ld      (cur_y), a
        ld      a, c
        call    draw_char
        pop     bc
        ld      (cur_x), bc
        ret
; TXT UNWRITE (indirection): H = physical column, L = physical row -> the
; character there as TXT RD CHAR reads it (carry true, A), or carry false
; and A = 0; the cursor does not move.
txt_unwrite:
        ld      bc, (cur_x)
        push    bc
        ld      a, (cur_flags)
        push    af
        ld      a, #4           ; no blob at the place read
        ld      (cur_flags), a
        ld      a, h
        ld      (cur_x), a
        ld      a, l
        ld      (cur_y), a
        call    rd_novalid
        pop     hl              ; H = the cursor flags
        ld      c, a
        ld      a, h
        ld      (cur_flags), a
        ld      a, c
        pop     bc
        ld      (cur_x), bc
        jp      cur_show

; TXT RD CHAR: the character at the cursor of the current stream (validated
; first) read back from the screen: a pixel is set where it differs from the
; paper, and the cell is compared with every matrix, the user table first,
; then the font; failing that, the same with the cell inverted (set where it
; is the paper). Carry set and A = the character, or carry clear and A = 0.
; The cursor does not move.
txt_rd_char:
        push    bc
        push    de
        push    hl
        call    cur_hide
        call    validate
        jr      rd_go
rd_novalid:                     ; the same at the cursor as it is
        push    bc
        push    de
        push    hl
        call    cur_hide
rd_go:
        call    mode_masks
        ld      a, (cur_x)
        ld      d, a
        ld      a, (cur_y)
        ld      e, a
        call    cell_addr_de
        call    rom_off
        ld      e, #0           ; matrix row
rd_line:
        push    hl
        ld      a, (lmask)
        ld      c, a
        ld      b, #8
        ld      d, #0
rd_px:
        ld      a, (txt_fill)   ; carry = this pixel differs from the paper
        xor     (hl)
        and     c
        jr      z, 1$
        scf
1$:     rl      d
        call    px_next
        djnz    rd_px
        ld      hl, #rd_buf
        ld      a, l
        add     a, e
        ld      l, a
        jr      nc, 2$
        inc     h
2$:     ld      (hl), d
        pop     hl
        ld      a, h
        add     a, #0x08
        ld      h, a
        inc     e
        ld      a, e
        cp      #8
        jr      nz, rd_line
        call    rom_restore
        ld      c, #0           ; 0: as read, &FF: inverted
rd_try:
        ld      a, (mtab_on)
        or      a
        jr      z, rd_font
        ld      hl, (mtab_ptr)
        ld      a, (mtab_first)
3$:     call    rd_cmp
        jr      nc, rd_found
        inc     a
        jr      nz, 3$
rd_font:
        xor     a
4$:     call    font_glyph
        call    rd_cmp
        jr      nc, rd_found
        inc     a
        jr      nz, 4$
        ld      a, c
        cpl
        ld      c, a
        or      a
        jr      nz, rd_try
        call    cur_show        ; not recognised: A = 0, carry clear
        jr      rd_out
rd_found:
        call    cur_show
        scf
rd_out:
        pop     hl
        pop     de
        pop     bc
        ret
; HL = a matrix: compare with rd_buf XOR C; carry clear if equal. HL moves
; to the next matrix; keeps A, C.
rd_cmp:
        push    af
        push    de
        ld      de, #rd_buf
        ld      b, #8
1$:     ld      a, (de)
        xor     c
        cp      (hl)
        jr      nz, 2$
        inc     hl
        inc     de
        djnz    1$
        pop     de
        pop     af
        or      a
        ret
2$:     ld      a, l
        add     a, b
        ld      l, a
        jr      nc, 3$
        inc     h
3$:     pop     de
        pop     af
        scf
        ret

hk_rom:
        jp      hk_u_rom_enable - hk_rom + HK   ; &B900 KL U ROM ENABLE
        jp      hk_u_rom_disable - hk_rom + HK  ; &B903 KL U ROM DISABLE
        jp      hk_l_rom_enable - hk_rom + HK   ; &B906 KL L ROM ENABLE
        jp      hk_l_rom_disable - hk_rom + HK  ; &B909 KL L ROM DISABLE
        jp      hk_rom_restore - hk_rom + HK    ; &B90C KL ROM RESTORE
        jp      hk_rom_select - hk_rom + HK     ; &B90F KL ROM SELECT
        jp      hk_curr_selection - hk_rom + HK ; &B912 KL CURR SELECTION
        jp      hk_probe_rom - hk_rom + HK      ; &B915 KL PROBE ROM
        jp      hk_rom_deselect - hk_rom + HK   ; &B918 KL ROM DESELECT
        jp      hk_ldir - hk_rom + HK           ; &B91B KL LDIR
        jp      hk_lddr - hk_rom + HK           ; &B91E KL LDDR
        jp      hk_poll_sync - hk_rom + HK      ; &B921 KL POLL SYNCHRONOUS
        ret                             ; &B924, &B927: no entries 12 and 13
        nop
        nop
        ret
        nop
        nop
        jp      hk_scan_needed - hk_rom + HK    ; &B92A KL SCAN NEEDED

; KL U ROM ENABLE / DISABLE, KL L ROM ENABLE / DISABLE: A = previous state.
hk_u_rom_enable:
        push    bc
        ld      bc, #0x00F7     ; new = (old AND C) OR B
        jr      hk_state
hk_u_rom_disable:
        push    bc
        ld      bc, #0x08FF
        jr      hk_state
hk_l_rom_enable:
        push    bc
        ld      bc, #0x00FB
        jr      hk_state
hk_l_rom_disable:
        push    bc
        ld      bc, #0x04FF
hk_state:
        di
        ld      a, (ga_config)
        push    af
        and     c
        or      b
hk_set_pop:                     ; set the gate array to A; pop AF, BC; EI
        ld      (ga_config), a
        ld      b, #0x7F
        out     (c), a
        pop     af
        pop     bc
        ei
        ret

hk_off:                         ; both ROMs off; A = the old state (BC kept)
        push    bc
        di
        ld      a, (ga_config)
        push    af
        or      #0x0C
        jr      hk_set_pop

; KL ROM RESTORE: A = a state returned by the entries above (AF corrupt;
; BC kept).
hk_rom_restore:
        push    bc
        push    af
        di
hk_restore_ab:                  ; take the ROM bits of A into the gate array
        and     #0x0C
        ld      b, a
        ld      a, (ga_config)
        and     #0xF3
        or      b
        jr      hk_set_pop

; KL ROM SELECT: C = ROM to select and enable; C = previous selection,
; B = previous state (AF corrupt).
hk_rom_select:
        di
        ld      a, (rom_sel)
        push    af
        ld      a, c
        ld      (rom_sel), a
        ld      b, #0xDF
        out     (c), c
        ld      a, (ga_config)
        push    af
        and     #0xF7
        ld      (ga_config), a
        ld      b, #0x7F
        out     (c), a
        pop     af
        ld      b, a
        pop     af
        ld      c, a
        ei
        ret

; KL CURR SELECTION: A = the selected upper ROM.
hk_curr_selection:
        ld      a, (rom_sel)
        ret

; KL PROBE ROM: C = ROM; A = its class, L = mark, H = version (B, F corrupt).
hk_probe_rom:
        push    de
        ld      e, c
        call    hk_rom_select - hk_rom + HK
        ld      a, (0xC000)
        ld      hl, (0xC001)
        push    af
        call    hk_rom_deselect - hk_rom + HK
        pop     af
        ld      c, e
        pop     de
        ret

; KL ROM DESELECT: C = ROM to select again, B = state to restore; C = the ROM
; that was selected (B corrupt, A and flags kept).
hk_rom_deselect:
        push    af
        di
        ld      a, (rom_sel)
        push    af
        ld      a, c
        ld      (rom_sel), a
        ld      a, b
        ld      b, #0xDF
        out     (c), c
        and     #0x0C
        ld      b, a
        ld      a, (ga_config)
        and     #0xF3
        or      b
        ld      (ga_config), a
        ld      b, #0x7F
        out     (c), a
        pop     af
        ld      c, a
        pop     af
        ei
        ret

; KL LDIR / KL LDDR with both ROMs disabled; F, BC, DE, HL as the
; instruction leaves them, A kept.
hk_ldir:
        push    af
        call    hk_off - hk_rom + HK
        ldir
        jr      hk_ld_end
hk_lddr:
        push    af
        call    hk_off - hk_rom + HK
        lddr
hk_ld_end:
        push    af              ; A = the old state, F from the block move
        call    hk_rom_restore - hk_rom + HK
        pop     af
        ex      (sp), hl        ; H = the caller's A, (sp) = HL
        ld      a, h
        pop     hl
        ret

; KL POLL SYNCHRONOUS: carry set if the synchronous event queue's first
; event has a higher priority than the event being processed (if any).
; A, flags corrupt.
hk_poll_sync:
        push    hl
        ld      hl, (sync_q)
        ld      a, h
        or      l
        jr      z, 2$           ; empty: carry false
        inc     hl
        inc     hl
        inc     hl
        ld      a, (hl)         ; class -> priority: bits 1-4, +16 if express
        ld      h, a
        rra
        and     #0x0F
        bit     6, h
        jr      z, 1$
        add     a, #16
1$:     ld      h, a
        ld      a, (cur_pri)
        cp      h               ; carry if the current priority is lower
2$:     pop     hl
        ret

; KL SCAN NEEDED: the next ticker interrupt scans the keyboard (AF, HL corrupt).
hk_scan_needed:
        ld      hl, #kb_div
        ld      (hl), #1
        ret

hk_end:

; ---- more kernel RAM routines (copied to HK2 at boot) ----------------------
; The restarts' and far calls' routines: in the firmware's RAM area, as the
; high kernel jumpblock's 512 bytes are full. Assembled at their ROM address,
; run at HK2 (X - hk2_rom + HK2).
hk2_rom:
; RST 1 LOW JUMP: jump to the inline low address (bit 15 set: upper ROM off,
; bit 14 set: lower ROM off, bits 13-0 the address); the ROM state is
; restored when the routine returns (4 bytes on the stack). KL LOW PCHL: the
; same with the low address in HL. Interrupts are enabled.
hk_low_pchl:
        di
        ld      (lp_word), hl
        push    hl
        ld      hl, #lp_word
        ex      (sp), hl        ; as if lp_word were the inline address
        jr      hk_lj
hk_low_jump:
        di
hk_lj:                          ; stack: pointer to the low address, return
        dec     sp
        dec     sp
        dec     sp
        dec     sp
        push    hl
        push    de
        push    bc
        push    af              ; AF BC DE HL, target, restore, state, return
        ld      hl, #12
        add     hl, sp
        ld      e, (hl)
        inc     hl
        ld      d, (hl)         ; DE -> the low address
        ld      a, (ga_config)
        ld      (hl), #0
        dec     hl
        ld      (hl), a         ; the state to restore
        dec     hl
        ld      (hl), #>(hk_lj_ret - hk2_rom + HK2)
        dec     hl
        ld      (hl), #<(hk_lj_ret - hk2_rom + HK2)
        ex      de, hl
        ld      c, (hl)
        inc     hl
        ld      b, (hl)         ; BC = the low address
        ex      de, hl
        dec     hl
        ld      a, b
        and     #0x3F
        ld      (hl), a
        dec     hl
        ld      (hl), c         ; the target
        ld      a, b
        rrca
        rrca
        rrca
        rrca
        and     #0x0C           ; U, L -> gate array bits 3, 2
        ld      b, a
        ld      a, (ga_config)
        and     #0xF3
        or      b
        ld      (ga_config), a
        ld      b, #0x7F
        out     (c), a
        pop     af
        pop     bc
        pop     de
        pop     hl
        ei
        ret                     ; to the target
hk_lj_ret:                      ; the target returns here: stack: state, return
        di
        ex      (sp), hl        ; L = the state, (sp) = HL
        push    bc
        push    af
        ld      a, l
        and     #0x0C
        ld      b, a
        ld      a, (ga_config)
        and     #0xF3
        or      b
        ld      (ga_config), a
        ld      b, #0x7F
        out     (c), a
        pop     af
        pop     bc
        pop     hl
        ei
        ret

; RST 4 RAM LAM: A = the RAM byte at HL, whatever the ROM state.
hk_ram_lam:
        push    bc
        push    de
        di
        ld      a, (ga_config)
        ld      d, a
        or      #0x0C
        ld      b, #0x7F
        out     (c), a
        ld      e, (hl)
        out     (c), d
        ld      a, e
        pop     de
        pop     bc
        ei
        ret

; Restarts that are not provided (SIDE CALL, FAR CALL, FIRM JUMP): step over
; the inline address and return.
hk_skip2:
        ex      (sp), hl
        inc     hl
        inc     hl
        ex      (sp), hl
        ret

; RST 7: the interrupt, with the lower ROM enabled while the firmware's
; handler runs; the ROM state is restored afterwards.
hk_irq:
        push    af
        push    bc
        ld      a, (ga_config)
        push    af
        and     #0xFB
        ld      (ga_config), a
        ld      b, #0x7F
        out     (c), a
        call    irq_rom
        pop     af
        ld      (ga_config), a
        ld      b, #0x7F
        out     (c), a
        pop     bc
        pop     af
        ei
        ret

; FAR CALL, KL FAR PCHL, KL FAR ICALL, SIDE CALL, KL SIDE PCHL: call
; fc_tgt in the ROM state and selection fc_rom names (0-251: select that
; upper ROM, upper ROM on, lower off; 252-255: no new selection, upper and
; lower ROM on/on, on/off, off/on, off/off); both are put back when it
; returns (4 bytes on the stack). Registers pass through both ways.
hk_far_pchl:                    ; HL = address, C = ROM byte
        di
        ld      (fc_tgt), hl
        push    af
        ld      a, c
        ld      (fc_rom), a
        pop     af
        jr      hk_far_core
hk_far_icall:                   ; HL -> a 3-byte far address
        di
        push    af
        push    de
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        inc     hl
        ld      a, (hl)
        ld      (fc_tgt), de
        ld      (fc_rom), a
        pop     de
        pop     af
        jr      hk_far_core
hk_far_call:                    ; RST 3: inline pointer to a far address
        di                      ; (in the jumpblock, &BB00-&BDFF, as an
        ex      (sp), hl        ;   extension ROM puts it there, it jumps:
        push    af              ;   the routine returns to the caller)
        push    de
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        inc     hl
        ld      a, h
        sub     #0xBB
        cp      #3
        jr      c, hk_far_jb
        push    hl              ; the return address, after the inline word
        ex      de, hl
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        inc     hl
        ld      a, (hl)
        ld      (fc_tgt), de
        ld      (fc_rom), a
hk_far_tail:                    ; stack: return, DE, AF, HL
        pop     hl
        pop     de
        pop     af
        ex      (sp), hl        ; (sp) = the return address, HL back
        jr      hk_far_core
hk_far_jb:                      ; the jumpblock form: stack DE, AF, HL, return
        ex      de, hl
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        inc     hl
        ld      a, (hl)
        ld      (fc_tgt), de
        ld      (fc_rom), a
        pop     de
        pop     af
        pop     hl
        jr      hk_far_core
hk_side_pchl:                   ; HL = a side address
        di
        push    hl
        push    af
        push    de
        ld      de, #0          ; no inline word to step over
        push    de
        jr      hk_side
hk_side_call:                   ; RST 2: inline side address
        di
        ex      (sp), hl
        push    af
        push    de
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        inc     hl
        push    hl              ; the return address
        ex      de, hl
hk_side:                        ; HL = side address: ROM fg_rom + bits 15-14
        ld      a, h
        rlca
        rlca
        and     #3
        ld      e, a
        ld      a, (fg_rom)
        add     a, e
        ld      (fc_rom), a
        ld      a, h
        or      #0xC0
        ld      h, a
        ld      (fc_tgt), hl
        pop     hl              ; 0 from KL SIDE PCHL: it was called, so
        ld      a, h            ;   its own return address is already there
        or      l
        jr      nz, 1$
        pop     de
        pop     af
        pop     hl
        jr      hk_far_core
1$:     push    hl
        jr      hk_far_tail
hk_far_core:                    ; interrupts off; stack: return
        dec     sp
        dec     sp
        dec     sp
        dec     sp
        dec     sp
        dec     sp
        push    hl
        push    de
        push    bc
        push    af              ; AF BC DE HL, target, restore, state, return
        ld      hl, #8
        add     hl, sp
        ld      de, (fc_tgt)
        ld      (hl), e
        inc     hl
        ld      (hl), d
        inc     hl
        ld      (hl), #<(hk_far_ret - hk2_rom + HK2)
        inc     hl
        ld      (hl), #>(hk_far_ret - hk2_rom + HK2)
        inc     hl
        ld      a, (ga_config)
        ld      (hl), a
        inc     hl
        ld      a, (rom_sel)
        ld      (hl), a
        ld      a, (fc_rom)
        ld      c, a
        cp      #252
        jr      nc, 1$
        ld      (rom_sel), a
        ld      b, #0xDF
        out     (c), c
        ld      b, #0x04        ; upper ROM on, lower off
        jr      2$
1$:     sub     #252            ; 252..255 -> 0, 4, 8, 12
        add     a, a
        add     a, a
        ld      b, a
2$:     ld      a, (ga_config)
        and     #0xF3
        or      b
        ld      (ga_config), a
        ld      b, #0x7F
        out     (c), a
        pop     af
        pop     bc
        pop     de
        pop     hl
        ei
        ret                     ; to the target
hk_far_ret:                     ; stack: state (gate array, ROM), return
        di
        ex      (sp), hl        ; L = the gate array byte, H = the ROM
        push    bc
        push    af
        ld      a, h
        ld      (rom_sel), a
        ld      c, a
        ld      b, #0xDF
        out     (c), c
        ld      a, l
        and     #0x0C
        ld      b, a
        ld      a, (ga_config)
        and     #0xF3
        or      b
        ld      (ga_config), a
        ld      b, #0x7F
        out     (c), a
        pop     af
        pop     bc
        pop     hl
        ei
        ret

; Boot: enter the foreground ROM at &C006 in the ROM state set in ga_config
; (BC, DE, HL pass through).
hk_enter:
        push    bc
        ld      a, (ga_config)
        ld      b, #0x7F
        out     (c), a
        pop     bc
        ei
        jp      0xC006
hk2_end:

        .include "src/events.s"
        .include "src/keytables.s"
        .include "src/printer.s"
        .include "src/cassette.s"
        .include "src/expand.s"

        .include "build/keymap.inc"

        .org    0x4000 - 224 * 8  ; characters 0-127 and 160-255
font:
        .include "build/font.inc"
