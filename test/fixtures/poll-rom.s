; Test fixture: asks KM TEST KEY about ESC (key 66) only when the host asks
; it to, as a program that polls between long pieces of work does. The host
; writes a request to &4003 (1: KM TEST KEY, 2: KM FLUSH, 3: KM WAIT CHAR);
; the fixture stores KM TEST KEY's answer (1 = down) at &4000 and KM WAIT
; CHAR's character at &4002, counts finished requests at &4001 and clears
; &4003.
        .module pollrom
        .area   _ROM (ABS)
        .org    0xC000
        .db     0, 1, 0, 0
        .dw     0xC000
        jp      start
start:
        ld      sp, #0xC000
        xor     a
        ld      (0x4001), a
        ld      (0x4003), a
wait:
        ld      a, (0x4003)
        or      a
        jr      z, wait
        cp      #2
        jr      z, flush
        cp      #3
        jr      z, waitc
        ld      a, #66          ; ESC
        call    0xBB1E          ; KM TEST KEY
        ld      a, #0
        jr      z, store
        inc     a
store:
        ld      (0x4000), a
        jr      done
flush:
        call    0xBD3D          ; KM FLUSH
        jr      done
waitc:
        call    0xBB06          ; KM WAIT CHAR
        ld      (0x4002), a
done:
        ld      hl, #0x4001
        inc     (hl)
        xor     a
        ld      (0x4003), a
        jr      wait
