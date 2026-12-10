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
; two seconds reads as &FF, no host). Block, at FH_BLK:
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
        ld      hl, #0
        ld      (FH_BLK + 8), hl
        ld      a, #0xFE
        ld      (FH_BLK + 1), a
        ld      d, #4
        ld      bc, #0
1$:     ld      a, (FH_BLK + 1)
        cp      #0xFE
        jr      nz, 2$
        dec     bc
        ld      a, b
        or      c
        jr      nz, 1$
        dec     d
        jr      nz, 1$
        ld      a, #0xFF
        ld      (FH_BLK + 1), a
2$:     ld      hl, (FH_BLK + 8)
        ret

; the name at HL (B characters, read from RAM even under a ROM) as a
; header's first 16 bytes at DE (upper case, padded with nulls) and as a
; CR-terminated host name at fh_name; a leading '!' is dropped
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
3$:     push    hl              ; the header: 16 bytes of nulls first
        ld      h, d
        ld      l, e
        ld      c, #16
4$:     ld      (hl), #0
        inc     hl
        dec     c
        jr      nz, 4$
        pop     hl
        ld      c, #16          ; at most 16 characters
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
7$:     ld      (de), a
        ld      0 (ix), a
        inc     de
        inc     ix
        inc     hl
        dec     b
        dec     c
        jr      5$
6$:     ld      0 (ix), #13
        pop     de
        ret

; fh_name from the header at HL (up to 16 characters, to the first null)
fh_hdrname:
        ld      de, #fh_name
        ld      b, #16
1$:     ld      a, (hl)
        or      a
        jr      z, 2$
        ld      (de), a
        inc     hl
        inc     de
        djnz    1$
2$:     ld      a, #13
        ld      (de), a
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
0$:     ld      a, #E_HOST      ; no such file, or no host: carry false,
        or      a               ;   zero false
        ret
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
        ld      hl, (FH_BLK + 12)
        ld      (in_len), hl
        ld      (in_hdr + H_LLEN), hl
5$:     ld      a, #1
        ld      (in_open), a
        ld      hl, #in_hdr
        ld      de, (in_hdr + H_DLOC)
        ld      bc, (in_hdr + H_LLEN)
        ld      a, (in_hdr + H_TYPE)
        scf
        ret

; CAS IN CLOSE / CAS IN ABANDON
cas_in_close:
        ld      a, (in_open)
        or      a
        jp      z, cas_err_open
cas_in_abandon:
        xor     a
        ld      (in_open), a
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
        ld      hl, (in_len)    ; refill: up to 2K from the file
        ld      de, (in_pos)
        or      a
        sbc     hl, de
        ld      de, #2048
        push    hl
        sbc     hl, de
        pop     hl
        jr      c, 1$
        ex      de, hl
1$:     ex      de, hl          ; DE = the length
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
        ld      a, #E_EOF
        or      a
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
        cp      #E_SOFTEOF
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
        cp      #E_SOFTEOF
        scf
        ret     nz
        ld      a, (in_hdrd)
        or      a
        scf
        ret     nz
        ld      a, #E_SOFTEOF
        or      a
        ret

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
        scf
        ret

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
        ld      hl, #out_hdr + 16
        ld      b, #48
1$:     ld      (hl), #0
        inc     hl
        djnz    1$
        ld      a, #T_ASCII
        ld      (out_hdr + H_TYPE), a
        ld      a, #0xFF
        ld      (out_hdr + H_FIRST), a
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
        scf
        ret

; send HL = address, DE = length at data offset (out_off), the file emptied
; on the first write. A = the status.
out_write:
        push    hl
        push    de
        ld      hl, #out_hdr
        call    fh_hdrname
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
        scf
        ret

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
        ld      hl, #out_hdr
        call    fh_hdrname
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
        scf
        ret

; the 128-byte header record of the write stream in its buffer: the AMSDOS
; name (user 0, name part and type part padded with spaces), the rest of the
; 64-byte header, the 24-bit length, the sum of bytes 0-66
hdr_record:
        ld      de, (out_buf)
        push    de
        ld      h, d
        ld      l, e
        ld      b, #128
1$:     ld      (hl), #0
        inc     hl
        djnz    1$
        pop     hl              ; user number 0, then 11 spaces
        inc     hl
        push    hl
        ld      b, #11
2$:     ld      (hl), #' '
        inc     hl
        djnz    2$
        pop     de              ; DE = the name part
        ld      hl, #out_hdr
        ld      b, #8
3$:     ld      a, (hl)         ; up to 8 characters, to '.' or the end
        or      a
        jr      z, 6$
        cp      #'.'
        jr      z, 4$
        ld      (de), a
        inc     hl
        inc     de
        djnz    3$
5$:     ld      a, (hl)         ; skip to '.' if longer
        or      a
        jr      z, 6$
        cp      #'.'
        jr      z, 4$
        inc     hl
        jr      5$
4$:     inc     hl              ; the type part
        ld      de, (out_buf)
        ld      a, #9
        add     a, e
        ld      e, a
        jr      nc, 7$
        inc     d
7$:     ld      b, #3
8$:     ld      a, (hl)
        or      a
        jr      z, 6$
        ld      (de), a
        inc     hl
        inc     de
        djnz    8$
6$:     ld      hl, #out_hdr + 16       ; bytes 16-63 as they are
        ld      de, (out_buf)
        ex      de, hl
        ld      bc, #16
        add     hl, bc
        ex      de, hl
        ld      bc, #48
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
        scf
        ret
