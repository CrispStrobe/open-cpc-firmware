; cassette.s -- the Cassette Manager's file entries, included by firmware.s,
; on files that an emulator host keeps (Brickwright): CAS IN OPEN / CLOSE /
; ABANDON / CHAR / DIRECT, CAS RETURN, CAS TEST EOF, CAS OUT OPEN / CLOSE /
; ABANDON / CHAR / DIRECT and CAS CATALOG, with the entry and exit
; conditions of SOFT 968 section 15 (the disc versions where they differ:
; a file is read and written whole, not in tape blocks).
;
; Files are kept as on an AMSDOS disc (SOFT 968 section 9.3): a file of any
; type but unprotected ASCII starts with a 128-byte header record (the
; 64-byte header, the 24-bit length at 64-66, the sum of bytes 0-66 at
; 67-68); an ASCII file is just its characters, and reading it stops at the
; CP/M end of file character &1A.
;
; The host is reached through a request block, the doorbell CrispBASIC CPC
; uses (rom/cpc/src/os.s host_call): the firmware fills the block, sets the
; status to &FE and waits; the host serves it between frames and writes the
; status (0 done, 1 not found, 2 no room, 3 failed; no answer within about
; half a second (many frames) reads as &FF, no host). Block, at FH_BLK:
;   +0 op  +1 status  +2,3 name (CR-terminated)  +4,5 address  +6,7 length
;   +8,9 result (bytes transferred)  +10,11 offset in the file
;   +12,13 file size (set by READ)  +14 flags (bit 0: empty the file first)
; Ops 1 LOAD, 2 SAVE and 3 CAT are CrispBASIC CPC's; this firmware uses
;   3 CAT    the file names, separated by two spaces, CR-terminated, at
;            address (at most length bytes)
;   4 READ   up to length bytes from offset to address; result = the count,
;            +12 = the file's size; status 1 if there is no such file
;   5 WRITE  length bytes from address at offset (flag bit 0: create or
;            empty the file first; a gap reads as zeros)

FH_BLK          = 0xB580        ; the request block (16 bytes)
fh_name         = 0xB590        ; 17: the name for the host, CR-terminated
in_open         = 0xB5A1        ; 1 while the read stream is open
in_mode         = 0xB5A2        ; 0 new, 1 characters, 2 read directly
in_hdrd         = 0xB5A3        ; 1 if the file has a header record
in_buf          = 0xB5A4        ; 2: the caller's 2K buffer
in_pos          = 0xB5A6        ; 2: characters read
in_len          = 0xB5A8        ; 2: the data's length
in_bpos         = 0xB5AA        ; 2: next character in the buffer
in_blen         = 0xB5AC        ; 2: characters in the buffer
out_open        = 0xB5AF
out_mode        = 0xB5B0        ; 0 new, 1 characters, 2 written directly
out_hdrd        = 0xB5B1        ; 1 if the file gets a header record
out_buf         = 0xB5B2        ; 2
out_cnt         = 0xB5B4        ; 2: characters in the buffer
out_off         = 0xB5B6        ; 2: data bytes already sent to the host
out_first       = 0xB5B8        ; 1 until the first write (which empties the file)
out_hdr         = 0xB5BC        ; 64: the write stream's header
in_hdr          = 0xB8A0        ; 64: the read stream's header
in_name         = 0xB8E0        ; 17: the read stream's name for the host
gl_buf          = 0xB8F1        ; 8: a drawn character (font_glyph)
out_name        = 0xB840        ; 17: the write stream's name for the host
fh_room         = 0xB851        ; fh_setname: places left in the name part

OP_CAT          = 3
OP_READ         = 4
OP_WRITE        = 5
H_TYPE          = 18            ; header fields
H_DLEN          = 19
H_DLOC          = 21
H_FIRST         = 23
H_LLEN          = 24
H_ENTRY         = 26
T_ASCII         = 0x16          ; unprotected ASCII, version 1
E_OPEN          = 0x0E          ; error numbers
E_EOF           = 0x0F
E_SOFTEOF       = 0x1A
E_HOST          = 0x20          ; (this firmware) no host, or the host failed

; CAS INITIALISE: both streams closed, the motor off.
cas_initialise:
        xor     a
        ld      (in_open), a
        ld      (out_open), a
        jp      cas_stop_motor

; CAS READ / CAS CHECK: HL = address, DE = length, A = sync character: a
; record from the tape. There is no tape (files are the host's), so, as on a
; machine whose tape plays nothing, the motor runs until ESC is pressed:
; then carry false, zero true, A = 0 (the break). CAS WRITE: the same, but
; it does not wait: with nothing to write to, it reports the break at once.
cas_read:
cas_check:
        call    cas_start_motor
        push    af
1$:     ld      a, #66          ; ESC
        call    key_is_down
        jr      z, 1$
        pop     af
        call    cas_restore_motor
        jr      cas_break
cas_write:
cas_break:
        xor     a               ; A = 0, zero true, carry false
        ret

; ---- the doorbell ---------------------------------------------------------------
; A = op, HL = address, DE = length, BC = offset, the name in fh_name, the
; flags in FH_BLK + 14. A = the status; HL = the result.
fh_call:
        ld      (FH_BLK + 4), hl
        ld      (FH_BLK + 6), de
        ld      (FH_BLK + 10), bc
        ld      hl, #fh_name
        ld      (FH_BLK + 2), hl
        ld      (FH_BLK), a
        ld      a, #0xFE
        ld      (FH_BLK + 1), a
        ld      bc, #0
1$:     ld      a, (FH_BLK + 1)
        cp      #0xFE
        jr      nz, 2$
        dec     bc
        ld      a, b
        or      c
        jr      nz, 1$
        ld      a, #0xFF
        ld      (FH_BLK + 1), a
2$:     ld      hl, (FH_BLK + 8)
        ret

; the name at HL (B characters, read from RAM even under a ROM) as a
; header's first 16 bytes at DE, in AMSDOS's form (user 0, the name part and
; the type part, upper case, padded with spaces, then 4 nulls), and as a
; CR-terminated host name at fh_name (at most 16 characters); a leading '!'
; is dropped
fh_setname:
        push    de
        ld      a, b
        or      a
        jr      z, 3$
        rst     0x20            ; RAM LAM
        cp      #'!'
        jr      nz, 3$
        inc     hl
        dec     b
3$:     ex      de, hl          ; the header: 0, 11 spaces, 4 nulls
        ld      (hl), #0
        inc     hl
        ld      c, #11
4$:     ld      (hl), #' '
        inc     hl
        dec     c
        jr      nz, 4$
        ld      c, #4
8$:     ld      (hl), #0
        inc     hl
        dec     c
        jr      nz, 8$
        ex      de, hl
        pop     de
        push    de
        inc     de              ; DE = the name part, 8 places
        ld      a, #8
        ld      (fh_room), a
        ld      c, #16          ; at most 16 characters for the host
        ld      ix, #fh_name
5$:     ld      a, b
        or      a
        jr      z, 6$
        ld      a, c
        or      a
        jr      z, 6$
        rst     0x20
        cp      #'a'
        jr      c, 7$
        cp      #'z' + 1
        jr      nc, 7$
        sub     #0x20
7$:     ld      0 (ix), a
        inc     ix
        cp      #'.'
        jr      nz, 9$
        pop     de              ; the type part, 3 places
        push    de
        ld      a, e
        add     a, #9
        ld      e, a
        jr      nc, 1$
        inc     d
1$:     ld      a, #3
        ld      (fh_room), a
        jr      2$
9$:     push    hl
        ld      hl, #fh_room
        dec     (hl)
        jp      m, 10$
        ld      (de), a
        inc     de
        jr      11$
10$:    inc     (hl)            ; full: the rest is left out
11$:    pop     hl
2$:     inc     hl
        dec     b
        dec     c
        jr      5$
6$:     ld      0 (ix), #13
        pop     de
        ret

; fh_name from the 17 bytes at HL (a name kept for a stream)
fh_kept:
        ld      de, #fh_name
        ld      bc, #17
        ldir
        ret

; error exits: carry false; A = the error number; zero false, or (cas_failz)
; zero true for a failure other than "not open" or "end of file"
cas_err_open:
        ld      a, #E_OPEN
        or      a
        ret
cas_failz:
        ld      a, #E_HOST
        cp      a
        ret

; ---- reading ---------------------------------------------------------------------
; CAS IN OPEN: B = name length, HL = name, DE = a 2K buffer.
cas_in_open:
        ld      a, (in_open)
        or      a
        jp      nz, cas_err_open
        ld      (in_buf), de
        ld      de, #in_hdr
        call    fh_setname
        ld      hl, #fh_name    ; keep the name for the reads
        ld      de, #in_name
        ld      bc, #17
        ldir
        ld      hl, (in_buf)    ; the first 128 bytes
        ld      de, #128
        ld      bc, #0
        xor     a
        ld      (FH_BLK + 14), a
        ld      a, #OP_READ
        call    fh_call
        or      a
        jr      z, 1$
        cp      #2
        jr      c, 0$           ; 1: no such file
        cp      #0xFF
        jp      nz, cas_failz   ; the host failed: zero true
        ld      a, #E_HOST      ; no host: carry false, zero false
        or      a
        ret
0$:     jp      cas_notfound

1$:     xor     a
        ld      (in_mode), a
        ld      (in_hdrd), a
        ld      h, a
        ld      l, a
        ld      (in_pos), hl
        ld      (in_bpos), hl
        ld      (in_blen), hl
        ld      hl, (FH_BLK + 8)
        ld      de, #128
        or      a
        sbc     hl, de
        jr      nz, 3$          ; shorter than a header record
        ld      hl, (in_buf)    ; the sum of bytes 0-66 against 67-68
        ld      de, #0
        ld      b, #67
2$:     ld      a, (hl)
        add     a, e
        ld      e, a
        jr      nc, 4$
        inc     d
4$:     inc     hl
        djnz    2$
        ld      a, (hl)
        cp      e
        jr      nz, 3$
        inc     hl
        ld      a, (hl)
        cp      d
        jr      nz, 3$
        ld      hl, (in_buf)    ; a header: its first 64 bytes, its length
        ld      de, #in_hdr
        ld      bc, #64
        ldir
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        ld      (in_len), de
        ld      a, #1
        ld      (in_hdrd), a
        jr      5$
3$:     ld      hl, #in_hdr + 16  ; none: a header made up as AMSDOS does
        ld      b, #48
6$:     ld      (hl), #0
        inc     hl
        djnz    6$
        ld      a, #T_ASCII
        ld      (in_hdr + H_TYPE), a
        ld      a, #0xFF
        ld      (in_hdr + H_FIRST), a
        ld      hl, (in_buf)
        ld      (in_hdr + H_DLOC), hl
        ld      hl, (FH_BLK + 12)       ; (its logical length: 0, unknown)
        ld      (in_len), hl
5$:     ld      a, #1
        ld      (in_open), a
        ld      hl, #in_hdr
        ld      de, (in_hdr + H_DLOC)
        ld      bc, (in_hdr + H_LLEN)
        or      a               ; zero false
        ld      a, (in_hdr + H_TYPE)
        scf
        ret

cas_notfound:
        ld      hl, #nf_text    ; no such file, as AMSDOS says it: the
        call    cas_print       ;   name, "not found"; A = &92 (an error
        ld      hl, #in_hdr + 1 ;   already reported), carry false, zero
        ld      b, #8           ;   true
        call    cas_printb
        ld      a, #'.'
        call    TXT_OUTPUT
        ld      b, #3
        call    cas_printb
        ld      hl, #nf_text + 3
        call    cas_print
        ld      a, #0x92
        cp      a
        ret
nf_text:
        .db     13, 10, 0
        .ascii  " not found"
        .db     13, 10, 0
cas_print:                      ; the text at HL to a null
        ld      a, (hl)
        or      a
        ret     z
        call    TXT_OUTPUT
        inc     hl
        jr      cas_print
cas_printb:                     ; B characters at HL
        ld      a, (hl)
        call    TXT_OUTPUT
        inc     hl
        djnz    cas_printb
        ret

; CAS IN CLOSE / CAS IN ABANDON
cas_in_close:
        ld      a, (in_open)
        or      a
        jp      z, cas_err_open
cas_in_abandon:
        xor     a
        ld      (in_open), a
cas_okay:                       ; carry true, zero false (A = &FF)
        ld      a, #0xFF
        or      a
        scf
        ret

; the next data character -> A, carry true; carry false (A = &0F, zero
; false) at the end. Fills the buffer from the host. Keeps BC, DE, HL.
in_peek:
        push    bc
        push    de
        push    hl
        ld      hl, (in_pos)
        ld      de, (in_len)
        or      a
        sbc     hl, de
        jr      nc, 9$          ; all read
        ld      hl, (in_bpos)
        ld      de, (in_blen)
        or      a
        sbc     hl, de
        jr      c, 2$
        ld      de, #2048       ; refill: 2K from the file (or what is left)
        ld      bc, (in_pos)
        ld      a, (in_hdrd)
        or      a
        jr      z, 3$
        ld      hl, #128
        add     hl, bc
        ld      b, h
        ld      c, l
3$:     ld      hl, #in_name
        push    de
        ld      de, #fh_name
        push    bc
        ld      bc, #17
        ldir
        pop     bc
        pop     de
        ld      hl, (in_buf)
        xor     a
        ld      (FH_BLK + 14), a
        ld      a, #OP_READ
        call    fh_call         ; HL = the count
        or      a
        jr      nz, 9$
        ld      a, h
        or      l
        jr      z, 9$
        ld      (in_blen), hl
        ld      hl, #0
        ld      (in_bpos), hl
2$:     ld      hl, (in_bpos)
        ld      de, (in_buf)
        add     hl, de
        ld      a, (hl)
        pop     hl
        pop     de
        pop     bc
        scf
        ret
9$:     pop     hl
        pop     de
        pop     bc
        ld      a, (in_hdrd)    ; the end of a file without a header whose
        or      a               ;   length is not a whole number of 128-byte
        jr      nz, 10$         ;   records: on a disc it is padded with &1A,
        ld      a, (in_len)     ;   so it ends as that does (A = &1A)
        and     #0x7F
        ld      a, #E_SOFTEOF
        jr      nz, 11$
10$:    ld      a, #E_EOF
11$:    or      a
        ret

; CAS IN CHAR: A = the next character, carry true. Carry false and zero
; false at the end (A = &0F), or at &1A in a file without a header (A = &1A;
; the character is still taken, so reading may go on).
cas_in_char:
        ld      a, (in_open)
        or      a
        jp      z, cas_err_open
        ld      a, (in_mode)
        cp      #2
        jp      z, cas_err_open
        ld      a, #1
        ld      (in_mode), a
        call    in_peek
        ret     nc
        push    hl
        ld      hl, (in_pos)
        inc     hl
        ld      (in_pos), hl
        ld      hl, (in_bpos)
        inc     hl
        ld      (in_bpos), hl
        pop     hl
ce_tail:                        ; A = the character: &1A without a header
        cp      #E_SOFTEOF      ;   ends the file (A = &1A, carry false)
        scf
        ret     nz
        ld      a, (in_hdrd)
        or      a
        ld      a, #E_SOFTEOF
        scf
        ret     nz
        or      a               ; carry false, zero false, A = &1A
        ret

; CAS RETURN: the last character read is read again next time. Every
; register and flag kept.
cas_return:
        push    af
        push    hl
        ld      hl, (in_pos)
        ld      a, h
        or      l
        jr      z, 1$
        dec     hl
        ld      (in_pos), hl
        ld      hl, (in_bpos)
        ld      a, h
        or      l
        jr      z, 2$
        dec     hl
        ld      (in_bpos), hl
        jr      1$
2$:     ld      (in_blen), hl   ; (0: refilled from in_pos next time)
1$:     pop     hl
        pop     af
        ret

; CAS TEST EOF: carry true if there is more to read; carry false and zero
; false at the end (A = &0F) or before &1A in a file without a header.
cas_test_eof:
        ld      a, (in_open)
        or      a
        jp      z, cas_err_open
        ld      a, (in_mode)
        cp      #2
        jp      z, cas_err_open
        ld      a, #1
        ld      (in_mode), a
        call    in_peek
        ret     nc
        jr      ce_tail

; CAS IN DIRECT: HL = where the whole file goes. HL = its entry address.
cas_in_direct:
        ld      a, (in_open)
        or      a
        jp      z, cas_err_open
        ld      a, (in_mode)
        or      a
        jp      nz, cas_err_open
        ld      a, #2
        ld      (in_mode), a
        push    hl
        ld      hl, #in_name
        ld      de, #fh_name
        ld      bc, #17
        ldir
        pop     hl
        ld      de, (in_len)
        ld      bc, #0
        ld      a, (in_hdrd)
        or      a
        jr      z, 1$
        ld      c, #128
1$:     xor     a
        ld      (FH_BLK + 14), a
        ld      a, #OP_READ
        call    fh_call
        or      a
        jp      nz, cas_failz
        ld      hl, (in_hdr + H_ENTRY)
        xor     a
        jp      cas_okay

; ---- writing ---------------------------------------------------------------------
; CAS OUT OPEN: B = name length, HL = name, DE = a 2K buffer. HL = the
; header to fill in (type, logical length, entry, user fields).
cas_out_open:
        ld      a, (out_open)
        or      a
        jp      nz, cas_err_open
        ld      (out_buf), de
        ld      de, #out_hdr
        call    fh_setname
        ld      hl, #fh_name    ; kept for the writes
        ld      de, #out_name
        ld      bc, #17
        ldir
        ld      hl, #out_hdr + 16
        ld      b, #48
1$:     ld      (hl), #0
        inc     hl
        djnz    1$
        ld      a, #T_ASCII     ; ASCII, data at the buffer until said
        ld      (out_hdr + H_TYPE), a   ;   otherwise
        ld      hl, (out_buf)
        ld      (out_hdr + H_DLOC), hl
        xor     a
        ld      (out_mode), a
        ld      h, a
        ld      l, a
        ld      (out_cnt), hl
        ld      (out_off), hl
        inc     a
        ld      (out_open), a
        ld      (out_first), a
        ld      hl, #out_hdr
        jp      cas_okay

; send HL = address, DE = length at data offset (out_off), the file emptied
; on the first write. A = the status.
out_write:
        push    hl
        push    de
        ld      hl, #out_name
        call    fh_kept
        pop     de
        ld      hl, (out_off)
        ld      a, (out_hdrd)
        or      a
        jr      z, 1$
        ld      bc, #128
        add     hl, bc
1$:     ld      b, h
        ld      c, l
        ld      a, (out_first)
        ld      (FH_BLK + 14), a
        xor     a
        ld      (out_first), a
        pop     hl
        ld      a, #OP_WRITE
        jp      fh_call

; the header record decided by the type, at the first character or block
out_settype:
        ld      a, (out_hdr + H_TYPE)
        cp      #T_ASCII
        ld      a, #0
        jr      z, 1$
        inc     a
1$:     ld      (out_hdrd), a
        ret

; CAS OUT CHAR: A = a character for the write stream.
cas_out_char:
        push    bc
        push    de
        push    hl
        ld      c, a
        ld      a, (out_open)
        or      a
        jr      z, 8$
        ld      a, (out_mode)
        cp      #2
        jr      z, 8$
        or      a
        jr      nz, 1$
        call    out_settype
        ld      a, #1
        ld      (out_mode), a
1$:     ld      hl, (out_cnt)
        ld      de, (out_buf)
        add     hl, de
        ld      (hl), c
        ld      hl, (out_cnt)
        inc     hl
        ld      (out_cnt), hl
        ld      a, h
        cp      #0x08           ; 2048: send the buffer
        jr      nz, 2$
        call    out_flush
        jr      nz, 9$
2$:     pop     hl
        pop     de
        pop     bc
        scf
        ret
8$:     pop     hl
        pop     de
        pop     bc
        jp      cas_err_open
9$:     pop     hl
        pop     de
        pop     bc
        jp      cas_failz

; the characters in the buffer to the host; zero true if that worked
out_flush:
        ld      de, (out_cnt)
        ld      a, d
        or      e
        ret     z
        ld      hl, (out_buf)
        call    out_write
        or      a
        ret     nz
        ld      hl, (out_off)
        ld      de, (out_cnt)
        add     hl, de
        ld      (out_off), hl
        ld      hl, #0
        ld      (out_cnt), hl
        xor     a
        ret

; CAS OUT DIRECT: HL = data, DE = length, BC = entry address, A = type.
cas_out_direct:
        push    af
        ld      a, (out_open)
        or      a
        jr      z, 1$
        ld      a, (out_mode)
        or      a
        jr      z, 2$
1$:     pop     af
        jp      cas_err_open
2$:     pop     af
        ld      (out_hdr + H_TYPE), a
        ld      (out_hdr + H_DLOC), hl
        ld      (out_hdr + H_DLEN), de
        ld      (out_hdr + H_LLEN), de
        ld      (out_hdr + H_ENTRY), bc
        ld      a, #2
        ld      (out_mode), a
        call    out_settype
        push    de
        call    out_write
        pop     de
        or      a
        jp      nz, cas_failz
        ld      (out_off), de
        xor     a
        jp      cas_okay

; CAS OUT CLOSE: the rest of the characters and the header record go to the
; host. Nothing written at all: nothing is kept (as AMSDOS does).
cas_out_close:
        ld      a, (out_open)
        or      a
        jp      z, cas_err_open
        call    out_flush
        jp      nz, cas_failz
        ld      a, (out_first)
        or      a
        jp      nz, cas_out_abandon     ; never written
        ld      a, (out_hdrd)
        or      a
        jp      z, cas_out_abandon      ; ASCII: no header record
        ld      hl, (out_hdr + H_LLEN)  ; the logical length, if not set
        ld      a, h
        or      l
        jr      nz, 1$
        ld      hl, (out_off)
        ld      (out_hdr + H_LLEN), hl
1$:     call    hdr_record              ; built in the buffer
        ld      hl, #out_name
        call    fh_kept
        ld      hl, (out_buf)
        ld      de, #128
        ld      bc, #0
        xor     a
        ld      (FH_BLK + 14), a
        ld      a, #OP_WRITE
        call    fh_call
        or      a
        jp      nz, cas_failz
cas_out_abandon:
        xor     a
        ld      (out_open), a
        jp      cas_okay

; the 128-byte header record of the write stream in its buffer: its 64-byte
; header (the name already in AMSDOS's form), the 24-bit length, the sum of
; bytes 0-66
hdr_record:
        ld      hl, (out_buf)
        ld      b, #128
1$:     ld      (hl), #0
        inc     hl
        djnz    1$
        ld      hl, #out_hdr
        ld      de, (out_buf)
        ld      bc, #64
        ldir
        ld      hl, (out_off)   ; 64-66: the length
        ex      de, hl
        ld      (hl), e
        inc     hl
        ld      (hl), d
        inc     hl
        ld      (hl), #0
        ld      hl, (out_buf)   ; 67-68: the sum of 0-66
        ld      de, #0
        ld      b, #67
9$:     ld      a, (hl)
        add     a, e
        ld      e, a
        jr      nc, 10$
        inc     d
10$:    inc     hl
        djnz    9$
        ld      (hl), e
        inc     hl
        ld      (hl), d
        ret

; ---- CAS CATALOG: DE = a 2K buffer. The host's file names, on the screen.
cas_catalog:
        ld      a, (in_open)
        or      a
        jp      nz, cas_err_open
        push    de
        ld      a, #13
        ld      (fh_name), a
        ex      de, hl
        ld      de, #2047
        ld      bc, #0
        ld      a, #OP_CAT
        call    fh_call
        pop     hl
        or      a
        jp      nz, cas_failz
1$:     ld      a, (hl)
        cp      #13
        jr      z, 2$
        call    TXT_OUTPUT
        inc     hl
        jr      1$
2$:     call    TXT_OUTPUT
        ld      a, #10
        call    TXT_OUTPUT
        ld      a, #3           ; carry false, zero false, as AMSDOS returns
        or      a               ;   from its catalogue
        ret
