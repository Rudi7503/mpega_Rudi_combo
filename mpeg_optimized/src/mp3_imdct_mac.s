; mp3_imdct_mac.s
; Apollo 68080 EMAC-Routinen fuer IMDCT36+Window+Overlap, IMDCT12, MS-Stereo & Antialiasing
; vasmm68k_mot -Fhunk -m68080 -opt-speed
;
; Verwendete 68080-EMAC-Befehle (via dc.w):
;   - $4E7A,$081C / $4E7A,$181D : MOVEC ACC0,d0 / ACC1,d1 (lesen mit Auto-Clear)
;   - $4C18,$3020 / $4C1A,$3031 : MACL (a0)+,d3,ACC0 / MACL (a2)+,d3,ACC1
;   - In _mp3_ms_stereo_mac: Scale-Up MAC/MSAC mit 1/sqrt(2) in Q31 ($5A82799A),
;     um L = (M+S)/sqrt(2) und R = (M-S)/sqrt(2) direkt in Hardware zu bilden.

        section code,code
        xdef    _mp3_imdct36_mac
        xdef    _mp3_imdct36_win_mac
        xdef    _mp3_imdct36_win_ov_mac
        xdef    _mp3_imdct36_all_asm
        xdef    _mp3_imdct12_mac
        xdef    _mp3_ms_stereo_mac
        xdef    _mp3_antialias_mac

; void mp3_imdct36_mac(const int32_t in_q18[18],
;                      const int32_t c0_q30[9][18],
;                      const int32_t c1_q30[9][18],
;                      int32_t sum0_q16[9],
;                      int32_t sum1_q16[9]);
_mp3_imdct36_mac:
        movem.l d2-d4/a2-a4,-(sp)
        move.l  28(sp),a1       ; a1 = in_q18[18]
        move.l  32(sp),a0       ; a0 = c0_q30
        move.l  36(sp),a2       ; a2 = c1_q30
        move.l  40(sp),a3       ; a3 = sum0_q16
        move.l  44(sp),a4       ; a4 = sum1_q16

        dc.w    $4E7A,$081C     ; clear ACC0
        dc.w    $4E7A,$081D     ; clear ACC1

        moveq   #8,d4           ; i = 0..8 (9 iterations)
.i_loop:
        move.l  a1,d2           ; save in_q18 base
        moveq   #5,d0           ; 6 iterations x 3 taps = 18 taps
.k_loop:
        move.l  (a1)+,d3
        dc.w    $4C18,$3020     ; maac (a0)+,d3,acc0
        dc.w    $4C1A,$3031     ; maac (a2)+,d3,acc1

        move.l  (a1)+,d3
        dc.w    $4C18,$3020
        dc.w    $4C1A,$3031

        move.l  (a1)+,d3
        dc.w    $4C18,$3020
        dc.w    $4C1A,$3031

        dbf     d0,.k_loop

        dc.w    $4E7A,$081C     ; movec ACC0,d0 (auto-clear)
        dc.w    $4E7A,$181D     ; movec ACC1,d1 (auto-clear)
        move.l  d0,(a3)+
        move.l  d1,(a4)+

        move.l  d2,a1           ; restore in_q18 base
        dbf     d4,.i_loop

        movem.l (sp)+,d2-d4/a2-a4
        rts

; void mp3_imdct36_win_mac(const int32_t in_q18[18],
;                          const int32_t c0_q30[9][18],
;                          const int32_t c1_q30[9][18],
;                          const int32_t win_q31[36],
;                          int32_t Y_q16[36]);
_mp3_imdct36_win_mac:
        movem.l d2-d4/a2-a6,-(sp)
        ; 8 regs = 32 bytes; args at 36(sp)
        movea.l 36(sp),a1       ; a1 = in_q18[18]
        movea.l 40(sp),a0       ; a0 = c0_q30
        movea.l 44(sp),a2       ; a2 = c1_q30
        movea.l 48(sp),a5       ; a5 = &win_q31[0]
        lea     72(a5),a6       ; a6 = &win_q31[18] (pre-dec -> 17..9)
        movea.l 52(sp),a3       ; a3 = &Y_q16[0]
        lea     72(a3),a4       ; a4 = &Y_q16[18] (pre-dec -> 17..9)

        dc.w    $4E7A,$081C     ; clear ACC0
        dc.w    $4E7A,$081D     ; clear ACC1

        moveq   #8,d4
.w_i_loop:
        move.l  a1,d2
        moveq   #5,d0
.w_k_loop:
        move.l  (a1)+,d3
        dc.w    $4C18,$3020     ; maac (a0)+,d3,acc0
        dc.w    $4C1A,$3031     ; maac (a2)+,d3,acc1
        move.l  (a1)+,d3
        dc.w    $4C18,$3020
        dc.w    $4C1A,$3031
        move.l  (a1)+,d3
        dc.w    $4C18,$3020
        dc.w    $4C1A,$3031
        dbf     d0,.w_k_loop

        dc.w    $4E7A,$081C     ; d0 = sum0_q16[i] (auto-clear)
        dc.w    $4E7A,$181D     ; d1 = sum1_q16[i] (auto-clear)

        ; Windowing with Q31 and Scale Up (bits[3:2]=01):
        ; Y[i]      = +(sum0 * win[i])     << 1 >> 32
        ; Y[17 - i] = -(sum0 * win[17-i])  << 1 >> 32
        ; Y[18 + i] = +(sum1 * win[18+i])  << 1 >> 32
        ; Y[35 - i] = +(sum1 * win[35-i])  << 1 >> 32
        move.l  -(a6),d3        ; d3 = win_q31[17 - i], a6 = &win_q31[17 - i]
        dc.w    $4C15,$0024     ; maac (a5),d0,acc0    (scale up)
        dc.w    $4C03,$0C35     ; msac d3,d0,acc1      (scale up)
        dc.w    $4E7A,$081C     ; d0 = Y[i]
        dc.w    $4E7A,$381D     ; d3 = Y[17 - i]
        move.l  d0,(a3)         ; Y[i]
        move.l  d3,-(a4)        ; Y[17 - i], a4 = &Y[17 - i]

        dc.w    $4C2D,$1024,72  ; maac 72(a5),d1,acc0  (win[18+i], scale up)
        dc.w    $4C2E,$1035,72  ; maac 72(a6),d1,acc1  (win[35-i], scale up)
        dc.w    $4E7A,$081C     ; d0 = Y[18 + i]
        dc.w    $4E7A,$181D     ; d1 = Y[35 - i]
        move.l  d0,72(a3)       ; Y[18 + i]
        move.l  d1,72(a4)       ; Y[35 - i]

        addq.l  #4,a3
        addq.l  #4,a5
        movea.l d2,a1
        dbf     d4,.w_i_loop

        movem.l (sp)+,d2-d4/a2-a6
        rts

; void mp3_imdct36_win_ov_mac(const int32_t in_q18[18],
;                             const int32_t c0_q30[9][18],
;                             const int32_t c1_q30[9][18],
;                             const int32_t win_q31[36],
;                             int32_t ov[18],
;                             int32_t *ts_col,
;                             int odd_s);
_mp3_imdct36_win_ov_mac:
        movem.l d2-d7/a2-a6,-(sp)
        ; 11 regs = 44 bytes; args at 48(sp)
        movea.l 48(sp),a1       ; a1 = in_q18[18]
        movea.l 52(sp),a0       ; a0 = c0_q30
        movea.l 56(sp),a2       ; a2 = c1_q30
        movea.l 60(sp),a5       ; a5 = &win_q31[0]
        lea     72(a5),a6       ; a6 = &win_q31[18]
        movea.l 64(sp),a3       ; a3 = &ov[0]
        lea     72(a3),a4       ; a4 = &ov[18]
        move.l  68(sp),d5       ; d5 = &time_samples_q16[0][s]
        move.l  d5,d6
        addi.l  #17*128,d6      ; d6 = &time_samples_q16[17][s]
        move.l  72(sp),d7       ; d7 = odd_s (0 or 1)

        dc.w    $4E7A,$081C     ; clear ACC0
        dc.w    $4E7A,$081D     ; clear ACC1

        moveq   #8,d4
.wo_i_loop:
        move.l  a1,d2
        moveq   #5,d0
.wo_k_loop:
        move.l  (a1)+,d3
        dc.w    $4C18,$3020     ; maac (a0)+,d3,acc0
        dc.w    $4C1A,$3031     ; maac (a2)+,d3,acc1
        move.l  (a1)+,d3
        dc.w    $4C18,$3020
        dc.w    $4C1A,$3031
        move.l  (a1)+,d3
        dc.w    $4C18,$3020
        dc.w    $4C1A,$3031
        dbf     d0,.wo_k_loop

        dc.w    $4E7A,$081C     ; d0 = sum0_q16[i] (auto-clear)
        dc.w    $4E7A,$181D     ; d1 = sum1_q16[i] (auto-clear)

        move.l  -(a6),d3        ; d3 = win_q31[17 - i]
        dc.w    $4C15,$0024     ; maac (a5),d0,acc0    (scale up)
        dc.w    $4C03,$0C35     ; msac d3,d0,acc1      (scale up)
        dc.w    $4E7A,$081C     ; d0 = Y[i]
        dc.w    $4E7A,$381D     ; d3 = Y[17 - i]

        ; Overlap-add with ov[i] and ov[17 - i]
        add.l   (a3),d0         ; d0 = Y[i] + ov[i]
        add.l   -(a4),d3        ; d3 = Y[17 - i] + ov[17 - i], a4 = &ov[17 - i]
        tst.l   d7
        beq.s   .wo_no_neg
        btst    #0,d4
        beq.s   .wo_neg_hi
        neg.l   d0
        bra.s   .wo_no_neg
.wo_neg_hi:
        neg.l   d3
.wo_no_neg:
        movea.l d5,a1
        move.l  d0,(a1)         ; time_samples_q16[i][s]
        addi.l  #128,d5
        movea.l d6,a1
        move.l  d3,(a1)         ; time_samples_q16[17 - i][s]
        subi.l  #128,d6

        ; Compute Y[18 + i] and Y[35 - i] directly into ov[i] and ov[17 - i]
        dc.w    $4C2D,$1024,72  ; maac 72(a5),d1,acc0  (win[18+i], scale up)
        dc.w    $4C2E,$1035,72  ; maac 72(a6),d1,acc1  (win[35-i], scale up)
        dc.w    $4E7A,$081C     ; d0 = Y[18 + i]
        dc.w    $4E7A,$181D     ; d1 = Y[35 - i]
        move.l  d0,(a3)+        ; ov[i] = Y[18 + i]
        move.l  d1,(a4)         ; ov[17 - i] = Y[35 - i]

        addq.l  #4,a5
        movea.l d2,a1
        dbf     d4,.wo_i_loop

        movem.l (sp)+,d2-d7/a2-a6
        rts

; uint32_t mp3_imdct36_all_asm(const int32_t in_q18[32][18],
;                              const int32_t c0_q30[9][18],
;                              const int32_t c1_q30[9][18],
;                              const int32_t win_q31[36],
;                              int32_t ov_ch[32][18],
;                              int32_t time_samples_q16[18][32],
;                              uint32_t ov_mask,
;                              int s_limit);
; _mp3_imdct36_all_asm:
;   Verarbeitet alle aktiven Subbaender s = 0..s_limit-1 einer Granule in einem Aufruf:
;   - Prueft pro Subband s auf Null-Spektrum (nz == 0)
;   - Nutzt die 32-Bit-Maske ov_mask: war ein Subband bereits beim letzten Mal 0,
;     wird es komplett uebersprungen; war nur das aktuelle Spektrum 0, wird lediglich
;     der vorhandene Overlap-Rest ausgeschrieben und geloescht.
;   - Fuer ungerade Subbaender (s & 1) wird die MP3-Frequenzinversion (i & 1)
;     direkt beim Schreiben in time_samples_q16 durch Negation beruecksichtigt.
;   - Rueckgabewert in d0: aktualisierte ov_mask fuer den naechsten Frame.
_mp3_imdct36_all_asm:
        movem.l d2-d7/a2-a6,-(sp)
        suba.w  #32,sp
        ; 0(sp)=s, 4(sp)=in_s, 8(sp)=ov_s, 12(sp)=ts_col, 16(sp)=ov_mask, 20(sp)=s_limit
        ; 24(sp)=k_cnt (0/1/2 fuer 6/12/18 Taps), 28(sp)=c_skip (48/24/0)
        ; args at 44 + 32 + 4 = 80(sp)
        clr.l   0(sp)           ; s = 0
        move.l  80(sp),4(sp)    ; in_s = &in_q18[0][0]
        move.l  96(sp),8(sp)    ; ov_s = &ov_ch[0][0]
        move.l  100(sp),12(sp)  ; ts_col = &time_samples_q16[0][0]
        move.l  104(sp),16(sp)  ; ov_mask
        move.l  108(sp),20(sp)  ; s_limit

        dc.w    $4E7A,$081C     ; clear ACC0
        dc.w    $4E7A,$081D     ; clear ACC1

.ia_s_loop:
        move.l  0(sp),d0        ; s
        cmpi.l  #32,d0
        bge.w   .ia_done

        moveq   #0,d1           ; nz0 = in[0..5]
        moveq   #0,d2           ; nz1 = in[6..11]
        moveq   #0,d3           ; nz2 = in[12..17]
        cmp.l   20(sp),d0       ; s < s_limit?
        bge.s   .ia_nz_zero
        movea.l 4(sp),a0
        or.l    (a0)+,d1
        or.l    (a0)+,d1
        or.l    (a0)+,d1
        or.l    (a0)+,d1
        or.l    (a0)+,d1
        or.l    (a0)+,d1
        or.l    (a0)+,d2
        or.l    (a0)+,d2
        or.l    (a0)+,d2
        or.l    (a0)+,d2
        or.l    (a0)+,d2
        or.l    (a0)+,d2
        or.l    (a0)+,d3
        or.l    (a0)+,d3
        or.l    (a0)+,d3
        or.l    (a0)+,d3
        or.l    (a0)+,d3
        or.l    (a0)+,d3
        tst.l   d3
        bne.s   .ia_set18
        tst.l   d2
        bne.s   .ia_set12
        tst.l   d1
        beq.s   .ia_nz_zero
        clr.l   24(sp)          ; k_cnt = 0 (6 Taps)
        move.l  #48,28(sp)      ; c_skip = 48 Bytes
        bra.s   .ia_active
.ia_set12:
        move.l  #1,24(sp)       ; k_cnt = 1 (12 Taps)
        move.l  #24,28(sp)      ; c_skip = 24 Bytes
        bra.s   .ia_active
.ia_set18:
        move.l  #2,24(sp)       ; k_cnt = 2 (18 Taps)
        clr.l   28(sp)          ; c_skip = 0 Bytes
        bra.s   .ia_active

.ia_nz_zero:
        moveq   #1,d2
        lsl.l   d0,d2           ; bit = 1 << s
        move.l  16(sp),d3       ; mask
        btst    d0,d3
        bne.s   .ia_flush_ov

        ; !(mask & bit): check early exit if s + 1 >= s_limit && (mask >> (s + 1)) == 0
        move.l  d0,d1
        addq.l  #1,d1           ; s + 1
        cmp.l   20(sp),d1
        blt.w   .ia_next_s
        lsr.l   d1,d3
        beq.w   .ia_done
        bra.w   .ia_next_s

.ia_flush_ov:
        not.l   d2
        and.l   d2,16(sp)       ; mask &= ~bit
        movea.l 8(sp),a0        ; ov_s
        movea.l 12(sp),a1       ; ts_col
        btst    #0,d0           ; s & 1?
        bne.s   .ia_fl_odd
        moveq   #17,d2
.ia_fl_ev:
        move.l  (a0),(a1)
        clr.l   (a0)+
        lea     128(a1),a1
        dbf     d2,.ia_fl_ev
        bra.w   .ia_next_s
.ia_fl_odd:
        moveq   #8,d2
.ia_fl_od:
        move.l  (a0),(a1)
        clr.l   (a0)+
        move.l  (a0),d3
        neg.l   d3
        move.l  d3,128(a1)
        clr.l   (a0)+
        lea     256(a1),a1
        dbf     d2,.ia_fl_od
        bra.w   .ia_next_s

.ia_active:
        moveq   #1,d2
        lsl.l   d0,d2
        or.l    d2,16(sp)       ; mask |= (1 << s)

        movea.l 4(sp),a1        ; in_s
        movea.l 84(sp),a0       ; c0_q30
        movea.l 88(sp),a2       ; c1_q30
        movea.l 92(sp),a5       ; &win_q31[0]
        lea     72(a5),a6       ; &win_q31[18]
        movea.l 8(sp),a3        ; &ov_s[0]
        lea     72(a3),a4       ; &ov_s[18]
        move.l  12(sp),d5       ; &ts[0][s]
        move.l  d5,d6
        addi.l  #17*128,d6      ; &ts[17][s]
        moveq   #1,d7
        and.l   d0,d7           ; odd_s = s & 1

        moveq   #8,d4
        move.l  24(sp),d0       ; k_cnt = 0 (6 Taps), 1 (12 Taps), 2 (18 Taps)
        beq.w   .ia_go_6
        cmpi.l  #1,d0
        beq.w   .ia_go_12

        ; --- Specialized 18-tap i_loop (0 dbra, 0 c_skip; PMU-verified -8.1%!) ---
.ia_i_18:
        move.l  a1,d2
        rept    9
        move.l  (a1)+,d3
        move.l  (a1)+,d1
        dc.w    $4C18,$3020
        dc.w    $4C1A,$3031
        dc.w    $4C18,$1020
        dc.w    $4C1A,$1031
        endr
        dc.w    $4E7A,$081C
        dc.w    $4E7A,$181D
        move.l  -(a6),d3
        dc.w    $4C15,$0024
        dc.w    $4C03,$0C35
        dc.w    $4E7A,$081C
        dc.w    $4E7A,$381D
        add.l   (a3),d0
        add.l   -(a4),d3
        movea.l d5,a1
        tst.l   d7
        beq.s   .ia_nn18
        btst    #0,d4
        beq.s   .ia_nh18
        neg.l   d0
        bra.s   .ia_nn18
.ia_nh18:
        neg.l   d3
.ia_nn18:
        move.l  d0,(a1)
        addi.l  #128,d5
        movea.l d6,a1
        move.l  d3,(a1)
        subi.l  #128,d6
        dc.w    $4C2D,$1024,72
        dc.w    $4C2E,$1035,72
        dc.w    $4E7A,$081C
        dc.w    $4E7A,$181D
        movea.l d2,a1
        move.l  d0,(a3)+
        move.l  d1,(a4)
        addq.l  #4,a5
        dbf     d4,.ia_i_18
        bra.w   .ia_next_s

        ; --- Specialized 12-tap i_loop ---
.ia_go_12:
.ia_i_12:
        move.l  a1,d2
        rept    6
        move.l  (a1)+,d3
        move.l  (a1)+,d1
        dc.w    $4C18,$3020
        dc.w    $4C1A,$3031
        dc.w    $4C18,$1020
        dc.w    $4C1A,$1031
        endr
        adda.w  #24,a0
        adda.w  #24,a2
        dc.w    $4E7A,$081C
        dc.w    $4E7A,$181D
        move.l  -(a6),d3
        dc.w    $4C15,$0024
        dc.w    $4C03,$0C35
        dc.w    $4E7A,$081C
        dc.w    $4E7A,$381D
        add.l   (a3),d0
        add.l   -(a4),d3
        movea.l d5,a1
        tst.l   d7
        beq.s   .ia_nn12
        btst    #0,d4
        beq.s   .ia_nh12
        neg.l   d0
        bra.s   .ia_nn12
.ia_nh12:
        neg.l   d3
.ia_nn12:
        move.l  d0,(a1)
        addi.l  #128,d5
        movea.l d6,a1
        move.l  d3,(a1)
        subi.l  #128,d6
        dc.w    $4C2D,$1024,72
        dc.w    $4C2E,$1035,72
        dc.w    $4E7A,$081C
        dc.w    $4E7A,$181D
        movea.l d2,a1
        move.l  d0,(a3)+
        move.l  d1,(a4)
        addq.l  #4,a5
        dbf     d4,.ia_i_12
        bra.w   .ia_next_s

        ; --- Specialized 6-tap i_loop ---
.ia_go_6:
.ia_i_6:
        move.l  a1,d2
        rept    3
        move.l  (a1)+,d3
        move.l  (a1)+,d1
        dc.w    $4C18,$3020
        dc.w    $4C1A,$3031
        dc.w    $4C18,$1020
        dc.w    $4C1A,$1031
        endr
        adda.w  #48,a0
        adda.w  #48,a2
        dc.w    $4E7A,$081C
        dc.w    $4E7A,$181D
        move.l  -(a6),d3
        dc.w    $4C15,$0024
        dc.w    $4C03,$0C35
        dc.w    $4E7A,$081C
        dc.w    $4E7A,$381D
        add.l   (a3),d0
        add.l   -(a4),d3
        movea.l d5,a1
        tst.l   d7
        beq.s   .ia_nn6
        btst    #0,d4
        beq.s   .ia_nh6
        neg.l   d0
        bra.s   .ia_nn6
.ia_nh6:
        neg.l   d3
.ia_nn6:
        move.l  d0,(a1)
        addi.l  #128,d5
        movea.l d6,a1
        move.l  d3,(a1)
        subi.l  #128,d6
        dc.w    $4C2D,$1024,72
        dc.w    $4C2E,$1035,72
        dc.w    $4E7A,$081C
        dc.w    $4E7A,$181D
        movea.l d2,a1
        move.l  d0,(a3)+
        move.l  d1,(a4)
        addq.l  #4,a5
        dbf     d4,.ia_i_6

.ia_next_s:
        addq.l  #1,0(sp)
        addi.l  #72,4(sp)
        addi.l  #72,8(sp)
        addq.l  #4,12(sp)
        bra.w   .ia_s_loop

.ia_done:
        move.l  16(sp),d0       ; return updated ov_mask
        adda.w  #32,sp
        movem.l (sp)+,d2-d7/a2-a6
        rts

; void mp3_imdct12_mac(const int32_t in_q18[18],
;                      const int32_t c0_q30[6][6],
;                      const int32_t c1_q30[6][6],
;                      int32_t Y_q16[36]);
; Computes 3 short windows (w=0..2) with pre-windowed imdct12_cos * short_window
; and accumulates into Y_q16[6 + w*6 + 0..11]. Caller zeros Y_q16[0..35] first.
_mp3_imdct12_mac:
        movem.l d2-d5/a2-a4,-(sp)
        ; 7 regs = 28 bytes; args at 32(sp)
        movea.l 32(sp),a1       ; in_q18[18]
        movea.l 44(sp),a3       ; Y_q16[0]
        lea     24(a3),a3       ; a3 = &Y_q16[6]

        dc.w    $4E7A,$081C     ; clear ACC0
        dc.w    $4E7A,$081D     ; clear ACC1

        moveq   #2,d5           ; w = 0, 1, 2
.w12_loop:
        movea.l 36(sp),a0       ; c0_q30 (rows 0..5)
        movea.l 40(sp),a2       ; c1_q30 (rows 6..11)
        moveq   #5,d4           ; i = 0..5 (6 pairs)
.i12_loop:
        movea.l a1,a4           ; in_q18 + w
        move.l  (a4),d3         ; k = 0
        dc.w    $4C18,$3020     ; maac (a0)+,d3,acc0
        dc.w    $4C1A,$3031     ; maac (a2)+,d3,acc1

        move.l  12(a4),d3       ; k = 1 (stride 3*4 = 12)
        dc.w    $4C18,$3020
        dc.w    $4C1A,$3031

        move.l  24(a4),d3       ; k = 2
        dc.w    $4C18,$3020
        dc.w    $4C1A,$3031

        move.l  36(a4),d3       ; k = 3
        dc.w    $4C18,$3020
        dc.w    $4C1A,$3031

        move.l  48(a4),d3       ; k = 4
        dc.w    $4C18,$3020
        dc.w    $4C1A,$3031

        move.l  60(a4),d3       ; k = 5
        dc.w    $4C18,$3020
        dc.w    $4C1A,$3031

        dc.w    $4E7A,$081C     ; d0 = ACC0
        dc.w    $4E7A,$181D     ; d1 = ACC1
        add.l   d0,(a3)         ; Y[6 + w*6 + i] += d0
        add.l   d1,24(a3)       ; Y[6 + w*6 + 6 + i] += d1
        addq.l  #4,a3
        dbf     d4,.i12_loop

        ; a3 advanced by 6*4 = 24 bytes (= next w*6!), and a1 += 4 (next w)
        addq.l  #4,a1
        dbf     d5,.w12_loop

        movem.l (sp)+,d2-d5/a2-a4
        rts

; void mp3_ms_stereo_mac(int32_t *left_q18, int32_t *right_q18, int count);
; Uses MAAAC + MASAC (Scale Up) with inv_sqrt2_q31 = 1518500250 ($5A82799A)
_mp3_ms_stereo_mac:
        movem.l d2-d3,-(sp)
        movea.l 12(sp),a0       ; left_q18
        movea.l 16(sp),a1       ; right_q18
        move.l  20(sp),d3       ; count
        subq.l  #1,d3
        bmi.s   .ms_done

        dc.w    $4E7A,$081C     ; clear ACC0
        dc.w    $4E7A,$081D     ; clear ACC1
        move.l  #$5A82799A,d2   ; inv_sqrt2_q31

.ms_loop:
        move.l  (a0),d0         ; M
        move.l  (a1),d1         ; S
        dc.w    $4C00,$2034     ; maaac d0,d2,acc0,acc1 (scale up)
        dc.w    $4C01,$2434     ; masac d1,d2,acc0,acc1 (scale up)
        dc.w    $4E7A,$081C     ; d0 = (M + S) * inv_sqrt2
        dc.w    $4E7A,$181D     ; d1 = (M - S) * inv_sqrt2
        move.l  d0,(a0)+
        move.l  d1,(a1)+
        dbf     d3,.ms_loop

.ms_done:
        movem.l (sp)+,d2-d3
        rts

; void mp3_antialias_mac(int32_t *xr_q18, int sb_end, const int32_t cs_q31[8], const int32_t ca_q31[8]);
_mp3_antialias_mac:
        movem.l d2-d5/a2-a5,-(sp)
        ; 8 regs = 32 bytes; args at 36(sp)
        movea.l 36(sp),a0       ; xr_q18
        lea     72(a0),a0       ; &xr_q18[18]
        movea.l a0,a1
        move.l  40(sp),d5       ; sb_end
        subq.l  #1,d5
        bmi.s   .aa_done
        movea.l 44(sp),a4       ; cs_q31 base
        movea.l 48(sp),a5       ; ca_q31 base

        dc.w    $4E7A,$081C     ; clear ACC0
        dc.w    $4E7A,$081D     ; clear ACC1

.aa_sb_loop:
        movea.l a4,a2
        movea.l a5,a3
        moveq   #7,d4
.aa_i_loop:
        move.l  -(a0),d0        ; pilota = p1[-i]
        move.l  (a1),d1         ; pilotb = p2[i]
        move.l  d0,d2
        or.l    d1,d2
        beq.s   .aa_skip
        move.l  (a2)+,d2        ; cs_q31[i]
        move.l  (a3)+,d3        ; ca_q31[i]
        dc.w    $4C00,$2024     ; maac d0,d2,acc0 (scale up)
        dc.w    $4C01,$3C24     ; msac d1,d3,acc0 (scale up)
        dc.w    $4C01,$2035     ; maac d1,d2,acc1 (scale up)
        dc.w    $4C00,$3035     ; maac d0,d3,acc1 (scale up)
        dc.w    $4E7A,$081C     ; d0 = p1[-i]
        dc.w    $4E7A,$181D     ; d1 = p2[i]
        move.l  d0,(a0)
        move.l  d1,(a1)+
        dbf     d4,.aa_i_loop
        bra.s   .aa_next_sb
.aa_skip:
        addq.l  #4,a1
        addq.l  #4,a2
        addq.l  #4,a3
        dbf     d4,.aa_i_loop
.aa_next_sb:
        lea     104(a0),a0      ; next sb*18 + 18
        lea     40(a1),a1       ; next sb*18 + 18
        dbf     d5,.aa_sb_loop

.aa_done:
        movem.l (sp)+,d2-d5/a2-a5
        rts
        end
