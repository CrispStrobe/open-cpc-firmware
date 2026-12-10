; events.s -- the Kernel's events, included by firmware.s: event blocks (KL
; INIT EVENT, KL EVENT, KL DISARM EVENT), the synchronous event queue (KL
; SYNC RESET, KL DEL SYNCHRONOUS, KL NEXT SYNC, KL DO SYNC, KL DONE SYNC,
; KL EVENT DISABLE / ENABLE; KL POLL SYNCHRONOUS is in the high kernel), the
; frame flyback, fast ticker and ticker lists, and the external command list
; (KL LOG EXT, KL FIND COMMAND for RSXs). Written from the published
; interface: SOFT 968 sections 11, 12 and 15, block layouts in Appendix X.
;
; Event block: 0,1 chain; 2 count; 3 class (bit 0 near address, bits 1-4
; priority, bit 6 express, bit 7 asynchronous); 4,5 routine; 6 ROM.
; Lists are chained through the first word of each block; a list's head
; variable is treated as a block whose chain is the head.

ff_list         = 0xB560        ; frame flyback list
ft_list         = 0xB562        ; fast ticker list
tk_list         = 0xB564        ; ticker list
sync_q          = 0xB566        ; synchronous events, highest priority first
pend_q          = 0xB568        ; asynchronous events kicked in the interrupt
cur_pri         = 0xB56A        ; priority of the event being processed
in_irq          = 0xB56B        ; 1 in the interrupt path
pend_busy       = 0xB56C        ; 1 while pend_q is being run
tmp_lvl         = 0xB56D
fc_tgt          = 0xB56E        ; 2: far call target (high kernel)
fc_rom          = 0xB570        ;    and ROM byte
fg_rom          = 0xB571        ; the foreground ROM (SIDE CALL)
ext_list        = 0xB572        ; RSXs, newest first
fcmd_name       = 0xB574        ; 2: KL FIND COMMAND's name
bk_map          = 0xB576        ; 2: the background ROMs started (bit n: ROM n)

EV_DISARMED     = 0xC0          ; -64

; ---- lists -------------------------------------------------------------------
; DE = the list's head variable, HL = a block. Z if the block is on the list,
; with DE = its predecessor; NZ (carry false) otherwise, DE = the last block.
; BC corrupt.
l_find:
        ld      a, (de)
        ld      c, a
        inc     de
        ld      a, (de)
        ld      b, a
        dec     de              ; BC = the next block
        or      c
        jr      z, 2$
        ld      a, c
        cp      l
        jr      nz, 1$
        ld      a, b
        cp      h
        ret     z
1$:     ld      d, b
        ld      e, c
        jr      l_find
2$:     or      #1
        ret
; append HL to the list at DE unless it is on it already. BC, DE corrupt.
l_append:
        call    l_find
        ret     z
        xor     a
        ld      (hl), a
        inc     hl
        ld      (hl), a
        dec     hl
        ex      de, hl
        ld      (hl), e
        inc     hl
        ld      (hl), d
        dec     hl
        ex      de, hl
        ret
; remove HL from the list at DE: carry true if it was on it. BC, DE corrupt.
l_remove:
        call    l_find
        ret     nz
        ld      a, (hl)
        ld      (de), a
        inc     hl
        inc     de
        ld      a, (hl)
        ld      (de), a
        dec     hl
        scf
        ret

; interrupts on again, unless in the interrupt path
ev_ei:
        push    af
        ld      a, (in_irq)
        or      a
        jr      nz, 1$
        ei
1$:     pop     af
        ret

; A = the priority of the event block at HL (bits 1-4 of the class, +16
; for an express event). Other registers kept.
ev_level:
        push    hl
        push    bc
        inc     hl
        inc     hl
        inc     hl
        ld      b, (hl)
        ld      a, b
        rra
        and     #0x0F
        bit     6, b
        jr      z, 1$
        add     a, #16
1$:     pop     bc
        pop     hl
        ret

; put the event block at HL on the synchronous queue, after those of the
; same or a higher priority. Interrupts off. HL kept; A, BC, DE corrupt.
sync_insert:
        call    ev_level
        ld      (tmp_lvl), a
        ld      de, #sync_q
1$:     ld      a, (de)
        ld      c, a
        inc     de
        ld      a, (de)
        ld      b, a
        dec     de              ; BC = the next block
        or      c
        jr      z, 2$
        push    hl
        ld      h, b
        ld      l, c
        call    ev_level
        ld      hl, #tmp_lvl
        cp      (hl)
        pop     hl
        jr      c, 2$           ; lower priority: go before it
        ld      d, b
        ld      e, c
        jr      1$
2$:     ld      (hl), c         ; block -> next; previous -> block
        inc     hl
        ld      (hl), b
        dec     hl
        ex      de, hl
        ld      (hl), e
        inc     hl
        ld      (hl), d
        ex      de, hl
        ret

; ---- calling event routines ------------------------------------------------
; Call the routine of the event block at HL: at a near address with DE =
; the block + 6, at a far address with HL = the block + 5. HL kept.
ev_call:
        push    hl
        inc     hl
        inc     hl
        inc     hl
        ld      a, (hl)         ; class
        inc     hl
        ld      e, (hl)
        inc     hl
        ld      d, (hl)         ; DE = routine, HL = block + 5
        rra
        jr      nc, 1$
        ex      de, hl          ; near: DE = block + 6
        inc     de
        call    2$
        pop     hl
        ret
1$:     di
        ld      (fc_tgt), de
        inc     hl
        ld      a, (hl)
        ld      (fc_rom), a
        dec     hl
        call    hk_far_core - hk2_rom + HK2
        call    ev_ei
        pop     hl
        ret
2$:     jp      (hl)

; Run an asynchronous event: its routine once per kick outstanding (the
; count goes down after each run, unless it was set to 0 or below).
ev_async_run:
        call    ev_ei
1$:     call    ev_call
        di
        inc     hl
        inc     hl
        ld      a, (hl)
        dec     hl
        dec     hl
        dec     a
        jp      m, 2$           ; count was 0 or less: done
        inc     hl
        inc     hl
        ld      (hl), a
        dec     hl
        dec     hl
        call    ev_ei
        or      a
        jr      nz, 1$
        ret
2$:     jp      ev_ei

; ---- entries -----------------------------------------------------------------
; KL INIT EVENT: HL = event block, B = class, C = ROM, DE = routine.
; HL = block + 7; interrupts on.
kl_init_event:
        di
        inc     hl
        inc     hl
        ld      (hl), #0        ; count
        inc     hl
        ld      (hl), b
        inc     hl
        ld      (hl), e
        inc     hl
        ld      (hl), d
        inc     hl
        ld      (hl), c
        inc     hl
        ei
        ret

; KL EVENT: kick the event block at HL (also from the interrupt path).
kl_event:
        di
        inc     hl
        inc     hl
        ld      a, (hl)
        or      a
        jp      m, ke_out       ; disarmed
        cp      #127
        jr      z, ke_out       ; at the maximum
        inc     (hl)
        or      a
        jr      nz, ke_out      ; already pending: counted
        inc     hl
        ld      a, (hl)         ; class
        dec     hl
        dec     hl
        dec     hl
        rla
        jr      nc, ke_sync
        rla
        jr      c, ke_now       ; express: at once
        ld      a, (in_irq)
        or      a
        jr      z, ke_now
        ld      de, #pend_q     ; normal, in the interrupt: after it
        call    l_append
        ret
ke_now: jp      ev_async_run
ke_sync:
        call    sync_insert
ke_out: jp      ev_ei

; KL DISARM EVENT: count -64. AF corrupt.
kl_disarm_event:
        push    hl
        inc     hl
        inc     hl
        ld      (hl), #EV_DISARMED
        pop     hl
        ret

; KL SYNC RESET: the synchronous queue empty, no current priority.
kl_sync_reset:
        di
        ld      hl, #0
        ld      (sync_q), hl
        xor     a
        ld      (cur_pri), a
        ei
        ret

; KL DEL SYNCHRONOUS: disarm the event at HL and take it off the queue.
kl_del_synchronous:
        call    kl_disarm_event
        di
        ld      de, #sync_q
        call    l_remove
        ei
        ret

; KL NEXT SYNC: carry and HL = the first queued event if its priority is
; above the current one, which it becomes; A = the previous priority.
kl_next_sync:
        di
        ld      hl, (sync_q)
        ld      a, h
        or      l
        jr      z, 1$
        call    ev_level
        ld      e, a
        ld      a, (cur_pri)
        cp      e
        jr      nc, 1$
        ld      d, a            ; the previous priority
        ld      a, (hl)         ; off the queue
        ld      (sync_q), a
        inc     hl
        ld      a, (hl)
        ld      (sync_q + 1), a
        dec     hl
        ld      a, e
        ld      (cur_pri), a
        ld      a, d
        ei
        scf
        ret
1$:     ei
        or      a
        ret

; KL DO SYNC: run the routine of the event at HL.
kl_do_sync = ev_call

; KL DONE SYNC: A = the previous priority, HL = the event: the priority
; back, the count down, the event queued again while kicks remain.
kl_done_sync:
        di
        ld      (cur_pri), a
        inc     hl
        inc     hl
        ld      a, (hl)
        dec     a
        jp      m, 1$           ; 0 or disarmed: leave it
        ld      (hl), a
        dec     hl
        dec     hl
        jr      z, 1$
        call    sync_insert
1$:     ei
        ret

; KL EVENT DISABLE / ENABLE: hide normal synchronous events (priority 16,
; above every normal one) or show them again. HL corrupt.
kl_event_disable:
        push    af
        ld      hl, #cur_pri
        ld      a, (hl)
        cp      #16
        jr      nc, 1$
        ld      (hl), #16
1$:     pop     af
        ret
kl_event_enable:
        push    af
        ld      hl, #cur_pri
        ld      a, (hl)
        cp      #16
        jr      nz, 1$
        ld      (hl), #0
1$:     pop     af
        ret

; KL NEW FRAME FLY / KL NEW FAST TICKER: HL = 9-byte block, B = class,
; C = ROM, DE = routine: its event set up and the block on the list.
kl_new_frame_fly:
        push    hl
        inc     hl
        inc     hl
        call    kl_init_event
        pop     hl
kl_add_frame_fly:
        ld      de, #ff_list
        jr      ev_add
kl_new_fast_ticker:
        push    hl
        inc     hl
        inc     hl
        call    kl_init_event
        pop     hl
kl_add_fast_ticker:
        ld      de, #ft_list
ev_add: push    bc
        di
        call    l_append
        ei
        pop     bc
        ret
kl_del_frame_fly:
        ld      de, #ff_list
        jr      ev_del
kl_del_fast_ticker:
        ld      de, #ft_list
ev_del: push    bc
        di
        call    l_remove
        ei
        pop     bc
        ret

; KL ADD TICKER: HL = 13-byte block, DE = count, BC = recharge.
kl_add_ticker:
        di
        push    hl
        inc     hl
        inc     hl
        ld      (hl), e
        inc     hl
        ld      (hl), d
        inc     hl
        ld      (hl), c
        inc     hl
        ld      (hl), b
        pop     hl
        ld      de, #tk_list
        call    l_append
        ei
        ret
; KL DEL TICKER: carry and DE = the count left if it was on the list.
kl_del_ticker:
        di
        ld      de, #tk_list
        call    l_remove
        jr      nc, 1$
        inc     hl
        inc     hl
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        ei
        scf
        ret
1$:     ei
        ret

; ---- the interrupt path --------------------------------------------------------
; Kick the event block at offset C of every block on the list whose head HL
; points at (the next block is read after the kick, which may take one off).
ev_kick_list:
        ld      a, (hl)
        inc     hl
        ld      h, (hl)
        ld      l, a
1$:     ld      a, h
        or      l
        ret     z
        push    hl
        push    bc
        ld      b, #0
        add     hl, bc
        call    kl_event
        pop     bc
        pop     hl
        ld      a, (hl)
        inc     hl
        ld      h, (hl)
        ld      l, a
        jr      1$

; every 1/300 s, at the start of the interrupt
ev_irq_enter:
        ld      a, #1
        ld      (in_irq), a
        ld      hl, #ft_list
        ld      c, #2
        jr      ev_kick_list

; every 1/50 s: the frame flyback list, then the ticker counts
ev_tick:
        ld      hl, #ff_list
        ld      c, #2
        call    ev_kick_list
        ld      hl, (tk_list)
1$:     ld      a, h
        or      l
        ret     z
        push    hl
        inc     hl
        inc     hl
        ld      e, (hl)
        inc     hl
        ld      d, (hl)         ; the count
        ld      a, d
        or      e
        jr      z, 2$           ; dormant
        dec     de
        ld      (hl), d
        dec     hl
        ld      (hl), e
        ld      a, d
        or      e
        jr      nz, 2$
        inc     hl              ; gone off: recharge, kick
        inc     hl
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        dec     hl
        dec     hl
        ld      (hl), d
        dec     hl
        ld      (hl), e
        pop     hl
        push    hl
        ld      de, #6
        add     hl, de
        call    kl_event
2$:     pop     hl
        ld      a, (hl)
        inc     hl
        ld      h, (hl)
        ld      l, a
        jr      1$

; at the end of the interrupt (interrupts off): run the asynchronous events
; it kicked, with interrupts on, unless an outer interrupt is doing so.
ev_irq_exit:
        xor     a
        ld      (in_irq), a
        ld      a, (pend_busy)
        or      a
        ret     nz
        inc     a
        ld      (pend_busy), a
1$:     ld      hl, (pend_q)
        ld      a, h
        or      l
        jr      z, 2$
        ld      a, (hl)         ; off the queue
        ld      (pend_q), a
        inc     hl
        ld      a, (hl)
        ld      (pend_q + 1), a
        dec     hl
        ei
        push    ix
        push    iy
        call    ev_async_run
        pop     iy
        pop     ix
        di
        jr      1$
2$:     xor     a
        ld      (pend_busy), a
        ret

; KL CHOKE OFF: every event list and queue emptied. B = the foreground ROM,
; C = &FF (the select address for a RAM program), DE = its entry (&C006).
kl_choke_off:
        di
        ld      hl, #ff_list
        ld      b, #pend_q + 2 - ff_list
1$:     ld      (hl), #0
        inc     hl
        djnz    1$
        xor     a
        ld      (cur_pri), a
        ld      a, (fg_rom)
        ld      b, a
        ld      c, #0xFF
        ld      de, #0xC006
        ei
        ret

; ---- external commands (RSXs) --------------------------------------------------
; KL LOG EXT: BC = a command table, HL = 4 bytes of RAM for the Kernel.
kl_log_ext:
        push    hl
        push    af
        di
        ld      de, (ext_list)  ; newest first
        ld      (hl), e
        inc     hl
        ld      (hl), d
        inc     hl
        ld      (hl), c
        inc     hl
        ld      (hl), b
        pop     af
        pop     hl
        ld      (ext_list), hl
        ei
        ret

; KL FIND COMMAND: HL = a name (bit 7 set on its last character). Carry
; true, HL = the routine's jumpblock entry and C = its ROM select (&FF for an
; RSX in RAM): the RSXs first, newest first, then the background ROMs that
; KL ROM WALK / KL INIT BACK started, lowest ROM first. Carry false if none
; has it. (Foreground ROMs are not searched.)
kl_find_command:
        ld      (fcmd_name), hl
        ld      hl, (ext_list)
1$:     ld      a, h
        or      l
        jr      z, 5$
        push    hl
        inc     hl
        inc     hl
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        ex      de, hl          ; the command table
        call    fc_scan
        pop     de
        ld      c, #0xFF
        ret     c
        ex      de, hl          ; the next RSX
        ld      a, (hl)
        inc     hl
        ld      h, (hl)
        ld      l, a
        jr      1$
5$:     ld      c, #0           ; the background ROMs
6$:     ld      hl, (bk_map)
        ld      b, c
        inc     b
7$:     srl     h
        rr      l
        djnz    7$              ; carry = bit C
        jr      nc, 8$
        push    bc
        call    hk_rom_select - hk_rom + HK
        push    bc
        ld      hl, #0xC004     ; its command table
        call    fc_scan
        pop     bc
        push    af
        push    hl
        call    hk_rom_deselect - hk_rom + HK
        pop     hl
        pop     af
        pop     bc
        ret     c
8$:     inc     c
        ld      a, c
        cp      #16
        jr      c, 6$
        or      a
        ret

; HL = a command table: carry and HL = the jumpblock entry of the name at
; fcmd_name, carry false if it is not there. A, BC, DE corrupt.
fc_scan:
        ld      c, (hl)
        inc     hl
        ld      b, (hl)         ; BC = the name table
        inc     hl              ; HL = jumpblock entry 0
2$:     ld      a, (bc)
        or      a
        ret     z               ; the end: carry false
        ld      de, (fcmd_name)
3$:     ld      a, (de)         ; compare one name
        push    hl
        ld      l, a
        ld      a, (bc)
        xor     l
        and     #0x7F
        pop     hl
        jr      nz, 4$
        ld      a, (bc)
        or      a
        jp      m, 6$           ; its last character matched...
        ld      a, (de)
        or      a
        jp      m, 4$           ; ... but the name is shorter
        inc     bc
        inc     de
        jr      3$
4$:     ld      a, (bc)         ; skip to the next name
        inc     bc
        or      a
        jp      p, 4$
        inc     hl
        inc     hl
        inc     hl
        jr      2$
6$:     ld      a, (de)         ; the name must end here too
        or      a
        jp      p, 4$
        scf
        ret

; KL INIT BACK: C = a ROM (0-15), DE / HL = the lowest / highest bytes of
; the memory pool. A background ROM there (not the foreground one) gets its
; initialisation entry called (&C006, its ROM on, the lower ROM off), which
; may take memory by moving DE and HL; on carry it joins the command
; servers. AF, B corrupt.
kl_init_back:
        ld      a, c
        cp      #16
        ret     nc
        ld      a, (fg_rom)
        cp      c
        ret     z
        push    bc
        push    hl
        call    hk_probe_rom - hk_rom + HK
        pop     hl
        and     #0x7F
        dec     a
        jr      nz, 9$          ; not a background ROM
        di
        ld      a, c
        ld      (fc_rom), a
        push    hl
        ld      hl, #0xC006
        ld      (fc_tgt), hl
        pop     hl
        call    hk_far_core - hk2_rom + HK2
        jr      nc, 9$
        pop     bc              ; (the ROM may have used C)
        push    bc
        push    hl              ; started: its bit in bk_map
        ld      hl, #1
        ld      a, c
        or      a
        jr      z, 2$
1$:     add     hl, hl
        dec     a
        jr      nz, 1$
2$:     ld      a, (bk_map)
        or      l
        ld      (bk_map), a
        ld      a, (bk_map + 1)
        or      h
        ld      (bk_map + 1), a
        pop     hl
9$:     pop     bc
        ret

; KL ROM WALK: KL INIT BACK for ROMs 15 down to 0. AF, BC corrupt.
kl_rom_walk:
        ld      c, #15
1$:     call    kl_init_back    ; (keeps C)
        dec     c
        jp      p, 1$
        ret
