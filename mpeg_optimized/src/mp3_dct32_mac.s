; mp3_dct32_mac.s
; Apollo 68080 Dual-MAC 32-Punkt-Polyphase-Synthesefilterbank & AMMX-Windowing
; vasmm68k_mot -Fhunk -m68080 -opt-speed
;
; Architektur-Ueberblick:
;   1. Symmetrie-Zerlegung (Butterfly):
;      - 32 Eingangs-Subbaender in_q16[0..31] werden in ev[0..15] (gerade) und
;        od[0..15] (ungerade) gefaltet; ev[0..15] wird erneut in ev_e[0..7] und
;        ev_o[0..7] zerlegt. Dadurch sinkt der Aufwand auf 384 MACs pro Zeitschritt.
;   2. 68080-EMAC-Opcodes (als dc.w fuer vasmm68k_mot kodiert):
;      - $4E7A,$081C / $4E7A,$081D : MOVEC ACC0,d0 / ACC1,d0 (liest & loescht ACC)
;      - $4E7A,$181D               : MOVEC ACC1,d1 (liest & loescht ACC1)
;      - $4C18,$3020               : MACL (a0)+,d3,ACC0  (32x32->ACC0)
;      - $4C1A,$3031               : MACL (a2)+,d3,ACC1  (32x32->ACC1)
;   3. Zwei Entry-Points:
;      - _mp3_polyphase_dct32_mac : einzelner Zeitschritt (Q16 -> V[64] in Q11)
;      - _mp3_filterbank_18_asm   : komplette 18-Schritt-Schleife inkl. DCT32,
;        Ringpuffer-Fortschaltung und 16-E-Register-AMMX-Windowing (e0..e15).

            section code,code

            xdef    _mp3_polyphase_dct32_mac
            xdef    _mp3_filterbank_18_asm

; void mp3_polyphase_dct32_mac(const int32_t in_q16[32],
;                              int16_t V[64],
;                              const int32_t *cos_ee_lo,
;                              const int32_t *cos_ee_hi,
;                              const int32_t *cos_eo_lo,
;                              const int32_t *cos_eo_hi,
;                              const int32_t *cos_odd_lo,
;                              const int32_t *cos_odd_hi);
_mp3_polyphase_dct32_mac:
            movem.l d2-d7/a2-a6,-(sp)
            suba.w  #128,sp             ; 64B ev[16] at (sp), 64B od[16] at 64(sp)

            ; Stack args: 11 regs (44B) + 128B + 4B ret = 176(sp)
            movea.l 176(sp),a0          ; in_q16[0]
            lea     128(a0),a1          ; in_q16[32]
            movea.l sp,a2               ; ev[0]
            lea     64(sp),a3           ; od[0]

            moveq   #15,d0
.butterfly:
            move.l  (a0)+,d1            ; in[j]
            move.l  -(a1),d2            ; in[31-j]
            move.l  d1,d3
            add.l   d2,d1               ; ev[j] = in[j] + in[31-j]
            sub.l   d2,d3               ; od[j] = in[j] - in[31-j]
            move.l  d1,(a2)+
            move.l  d3,(a3)+
            dbf     d0,.butterfly

            ; Second butterfly on ev[0..15] in-place:
            ; (sp)..28(sp) = ev_e[0..7] = ev[j] + ev[15-j]
            ; 32(sp)..60(sp) = ev_o[0..7] = ev[j] - ev[15-j]
            movea.l sp,a0
            lea     64(sp),a1
            moveq   #7,d0
.ev_butterfly:
            move.l  (a0),d1
            move.l  -(a1),d2
            move.l  d1,d3
            add.l   d2,d1
            sub.l   d2,d3
            move.l  d1,(a0)+
            move.l  d3,(a1)
            dbf     d0,.ev_butterfly

            ; Clear ACC0 and ACC1
            dc.w    $4E7A,$081C
            dc.w    $4E7A,$081D

            movea.l 180(sp),a4          ; a4 = V[0]
            clr.w   32(a4)              ; V[16] = 0
            lea     96(a4),a5           ; a5 = &V[48]
            lea     64(a4),a6           ; a6 = &V[32]
            move.l  #32767,d6           ; +32767 clamp
            move.l  #-32768,d7          ; -32768 clamp

            ; --- Pass 1a: 4 even-even pairs (k = 0,4,8,12 in ACC0, k = 16,20,24,28 in ACC1) ---
            movea.l 184(sp),a0          ; cos_ee_lo
            movea.l 188(sp),a2          ; cos_ee_hi
            moveq   #0,d4               ; off = 0, 8, 16, 24
            moveq   #3,d5
.ee_loop:
            movea.l sp,a1               ; a1 = &ev_e[0]
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031

            dc.w    $4E7A,$081C
            dc.w    $4E7A,$181D

            cmp.l   d6,d0
            ble.s   .ee_hi0
            move.l  d6,d0
.ee_hi0:    cmp.l   d7,d0
            bge.s   .ee_lo0
            move.l  d7,d0
.ee_lo0:    move.l  d4,d2
            neg.l   d2
            move.w  d0,(a5,d4.l)
            move.w  d0,(a5,d2.l)

            cmp.l   d6,d1
            ble.s   .ee_hi1
            move.l  d6,d1
.ee_hi1:    cmp.l   d7,d1
            bge.s   .ee_lo1
            move.l  d7,d1
.ee_lo1:    move.w  d1,(a4,d4.l)
            neg.w   d1
            move.w  d1,(a6,d2.l)

            addq.l  #8,d4
            dbf     d5,.ee_loop

            ; --- Pass 1b: 4 even-odd pairs (k = 2,6,10,14 in ACC0, k = 18,22,26,30 in ACC1) ---
            movea.l 192(sp),a0          ; cos_eo_lo
            movea.l 196(sp),a2          ; cos_eo_hi
            moveq   #4,d4               ; off = 4, 12, 20, 28
            moveq   #3,d5
.eo_loop:
            lea     64(sp),a1           ; a1 = &ev_o[0] end (stored backwards 60..32(sp))
            move.l  -(a1),d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  -(a1),d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  -(a1),d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  -(a1),d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  -(a1),d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  -(a1),d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  -(a1),d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  -(a1),d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031

            dc.w    $4E7A,$081C
            dc.w    $4E7A,$181D

            cmp.l   d6,d0
            ble.s   .eo_hi0
            move.l  d6,d0
.eo_hi0:    cmp.l   d7,d0
            bge.s   .eo_lo0
            move.l  d7,d0
.eo_lo0:    move.l  d4,d2
            neg.l   d2
            move.w  d0,(a5,d4.l)
            move.w  d0,(a5,d2.l)

            cmp.l   d6,d1
            ble.s   .eo_hi1
            move.l  d6,d1
.eo_hi1:    cmp.l   d7,d1
            bge.s   .eo_lo1
            move.l  d7,d1
.eo_lo1:    move.w  d1,(a4,d4.l)
            neg.w   d1
            move.w  d1,(a6,d2.l)

            addq.l  #8,d4
            dbf     d5,.eo_loop

            ; --- Pass 2: 8 odd pairs (k = 1,3..15 in ACC0, k = 17,19..31 in ACC1) ---
            movea.l 200(sp),a0          ; cos_odd_lo
            movea.l 204(sp),a2          ; cos_odd_hi
            moveq   #2,d4               ; byte offset off = 2, 6, 10, ..., 30
            moveq   #7,d5
.odd_loop:
            lea     64(sp),a1           ; a1 = &od[0]
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031

            dc.w    $4E7A,$081C
            dc.w    $4E7A,$181D

            cmp.l   d6,d0
            ble.s   .o_hi0
            move.l  d6,d0
.o_hi0:     cmp.l   d7,d0
            bge.s   .o_lo0
            move.l  d7,d0
.o_lo0:
            move.l  d4,d2
            neg.l   d2
            move.w  d0,(a5,d4.l)
            move.w  d0,(a5,d2.l)

            cmp.l   d6,d1
            ble.s   .o_hi1
            move.l  d6,d1
.o_hi1:     cmp.l   d7,d1
            bge.s   .o_lo1
            move.l  d7,d1
.o_lo1:
            move.w  d1,(a4,d4.l)
            neg.w   d1
            move.w  d1,(a6,d2.l)

            addq.l  #4,d4
            dbf     d5,.odd_loop

            adda.w  #128,sp
            movem.l (sp)+,d2-d7/a2-a6
            rts

; _mp3_filterbank_18_asm:
;   Fuehrt alle 18 Zeitschritte einer Granule (MP3) bzw. eines Halbrahmens (MP2)
;   am Stueck aus, um Funktionsaufruf- und Stack-Overhead zu eliminieren:
;     1) Ringpuffer-Zeiger vp = (vp - 64) & 1023 (Zero-Copy statt memmove)
;     2) DCT32-Butterfly + 384-MAC auf ACC0/ACC1 -> Vcur[0..63] (gesaettigt)
;     3) 512-Tap-Polyphase-Windowing (D_q14 * V_delay) ueber 16 AMMX-Register:
;        e8..e11 (Chunks 0..3) und e12..e15 (Chunks 4..7) akkumulieren alle
;        8x4 = 32 PCM-Samples parallel mit pmulh + paddw/psubw ohne U[512]-Kopie.
;     4) Shift << 6, Clamping [-32768..32767] und Store in pcm_dst (Stride 2*ch).
;
; void mp3_filterbank_18_asm(const int32_t time_samples_q16[18][32],
;                            int16_t V[1024],
;                            int *v_pos_ptr,
;                            const int16_t *d_q14,
;                            int16_t *pcm_dst,
;                            int channels,
;                            const int32_t *const cos_ptrs[6]);
_mp3_filterbank_18_asm:
            movem.l d2-d7/a2-a6,-(sp)
            suba.w  #224,sp
            ; 0..127(sp): ev/od[32], 128..191(sp): pcm32[32]
            ; 192(sp)=vp, 196(sp)=in_ptr, 200(sp)=pcm_dst, 204(sp)=t_rem
            ; 208(sp)=pcm_stride, 212(sp)=stride_bytes, 216(sp)=Vcur
            ; args at 44 + 224 + 4 = 272(sp)
            movea.l 280(sp),a0
            move.l  (a0),192(sp)        ; vp
            move.l  272(sp),196(sp)     ; in_ptr = &time_samples_q16[0][0]
            move.l  288(sp),200(sp)     ; pcm_dst
            moveq   #17,d0
            move.l  d0,204(sp)          ; t_rem = 17..0
            move.l  292(sp),d0          ; channels
            add.l   d0,d0
            move.l  d0,212(sp)          ; stride_bytes = channels * 2
            lsl.l   #5,d0
            move.l  d0,208(sp)          ; pcm_stride = channels * 64

            dc.w    $4E7A,$081C         ; clear ACC0
            dc.w    $4E7A,$081D         ; clear ACC1

.fb18_loop:
            ; --- 1. Advance ringbuffer vp = (vp - 64) & 1023 ---
            move.l  192(sp),d0
            subi.l  #64,d0
            andi.l  #1023,d0
            move.l  d0,192(sp)
            add.l   d0,d0
            movea.l 276(sp),a4          ; V_base
            adda.l  d0,a4               ; Vcur
            move.l  a4,216(sp)

            ; --- 2. DCT32 Butterfly + 384-MAC (4x-Unroll auf kleiner Schleife war auf A6000 schneller als 16x dbra.l) ---
            movea.l 196(sp),a0          ; in_ptr
            lea     128(a0),a1
            movea.l sp,a2               ; ev[0]
            lea     64(sp),a3           ; od[0]
            moveq   #3,d0
.fb_bfly:
            move.l  (a0)+,d1
            move.l  -(a1),d2
            move.l  d1,d3               ; Fusing-Paar: move.l + sub.l auf d3
            sub.l   d2,d3
            add.l   d2,d1
            move.l  d1,(a2)+
            move.l  d3,(a3)+

            move.l  (a0)+,d1
            move.l  -(a1),d2
            move.l  d1,d3
            sub.l   d2,d3
            add.l   d2,d1
            move.l  d1,(a2)+
            move.l  d3,(a3)+

            move.l  (a0)+,d1
            move.l  -(a1),d2
            move.l  d1,d3
            sub.l   d2,d3
            add.l   d2,d1
            move.l  d1,(a2)+
            move.l  d3,(a3)+

            move.l  (a0)+,d1
            move.l  -(a1),d2
            move.l  d1,d3
            sub.l   d2,d3
            add.l   d2,d1
            move.l  d1,(a2)+
            move.l  d3,(a3)+
            dbra.l  d0,.fb_bfly

            movea.l sp,a0
            lea     64(sp),a1
            moveq   #1,d0
.fb_ev_bfly:
            move.l  (a0),d1
            move.l  -(a1),d2
            move.l  d1,d3               ; Fusing-Paar: move.l + sub.l auf d3
            sub.l   d2,d3
            add.l   d2,d1
            move.l  d1,(a0)+
            move.l  d3,(a1)

            move.l  (a0),d1
            move.l  -(a1),d2
            move.l  d1,d3
            sub.l   d2,d3
            add.l   d2,d1
            move.l  d1,(a0)+
            move.l  d3,(a1)

            move.l  (a0),d1
            move.l  -(a1),d2
            move.l  d1,d3
            sub.l   d2,d3
            add.l   d2,d1
            move.l  d1,(a0)+
            move.l  d3,(a1)

            move.l  (a0),d1
            move.l  -(a1),d2
            move.l  d1,d3
            sub.l   d2,d3
            add.l   d2,d1
            move.l  d1,(a0)+
            move.l  d3,(a1)
            dbra.l  d0,.fb_ev_bfly

            clr.w   32(a4)              ; Vcur[16] = 0
            lea     96(a4),a5           ; &Vcur[48]
            lea     64(a4),a6           ; &Vcur[32]
            move.l  #32767,d6
            move.l  #-32768,d7

            ; Pass 1a: even-even (8 Taps je Iteration, dbra.l aussen)
            movea.l 296(sp),a3          ; cos_ptrs
            movea.l (a3),a0             ; cos_ee_lo
            movea.l 4(a3),a2            ; cos_ee_hi
            moveq   #0,d4
            moveq   #3,d5
.fb_ee:
            movea.l sp,a1
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031

            dc.w    $4E7A,$081C
            dc.w    $4E7A,$181D
            cmp.l   d6,d0
            ble.s   .fbee_h0
            move.l  d6,d0
.fbee_h0:   cmp.l   d7,d0
            bge.s   .fbee_l0
            move.l  d7,d0
.fbee_l0:   move.l  d4,d2
            neg.l   d2                  ; Fusing-Paar: move.l + neg.l auf d2
            move.w  d0,(a5,d4.l)
            move.w  d0,(a5,d2.l)
            cmp.l   d6,d1
            ble.s   .fbee_h1
            move.l  d6,d1
.fbee_h1:   cmp.l   d7,d1
            bge.s   .fbee_l1
            move.l  d7,d1
.fbee_l1:   move.w  d1,(a4,d4.l)
            neg.w   d1
            move.w  d1,(a6,d2.l)
            addq.l  #8,d4
            dbra.l  d5,.fb_ee

            ; Pass 1b: even-odd (8 Taps je Iteration, dbra.l aussen)
            movea.l 296(sp),a3
            movea.l 8(a3),a0            ; cos_eo_lo
            movea.l 12(a3),a2           ; cos_eo_hi
            moveq   #4,d4
            moveq   #3,d5
.fb_eo:
            lea     64(sp),a1
            move.l  -(a1),d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  -(a1),d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  -(a1),d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  -(a1),d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  -(a1),d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  -(a1),d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  -(a1),d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  -(a1),d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031

            dc.w    $4E7A,$081C
            dc.w    $4E7A,$181D
            cmp.l   d6,d0
            ble.s   .fbeo_h0
            move.l  d6,d0
.fbeo_h0:   cmp.l   d7,d0
            bge.s   .fbeo_l0
            move.l  d7,d0
.fbeo_l0:   move.l  d4,d2
            neg.l   d2                  ; Fusing-Paar
            move.w  d0,(a5,d4.l)
            move.w  d0,(a5,d2.l)
            cmp.l   d6,d1
            ble.s   .fbeo_h1
            move.l  d6,d1
.fbeo_h1:   cmp.l   d7,d1
            bge.s   .fbeo_l1
            move.l  d7,d1
.fbeo_l1:   move.w  d1,(a4,d4.l)
            neg.w   d1
            move.w  d1,(a6,d2.l)
            addq.l  #8,d4
            dbra.l  d5,.fb_eo

            ; Pass 2: odd (16 Taps je Iteration)
            movea.l 296(sp),a3
            movea.l 16(a3),a0           ; cos_odd_lo
            movea.l 20(a3),a2           ; cos_odd_hi
            moveq   #2,d4
            moveq   #7,d5
.fb_odd:
            lea     64(sp),a1
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031
            move.l  (a1)+,d3
            dc.w    $4C18,$3020
            dc.w    $4C1A,$3031

            dc.w    $4E7A,$081C
            dc.w    $4E7A,$181D
            cmp.l   d6,d0
            ble.s   .fbo_h0
            move.l  d6,d0
.fbo_h0:    cmp.l   d7,d0
            bge.s   .fbo_l0
            move.l  d7,d0
.fbo_l0:    move.l  d4,d2
            neg.l   d2
            move.w  d0,(a5,d4.l)
            move.w  d0,(a5,d2.l)
            cmp.l   d6,d1
            ble.s   .fbo_h1
            move.l  d6,d1
.fbo_h1:    cmp.l   d7,d1
            bge.s   .fbo_l1
            move.l  d7,d1
.fbo_l1:    move.w  d1,(a4,d4.l)
            neg.w   d1
            move.w  d1,(a6,d2.l)
            addq.l  #4,d4
            dbf     d5,.fb_odd

            ; --- 3. AMMX 512-tap Direct Window (16 E-registers e0..e15, 8 chunks parallel!) ---
            movea.l 276(sp),a2          ; V_base
            move.l  192(sp),d3          ; vp
            add.l   d3,d3               ; d3 = vp_bytes (64-byte aligned, no intra-chunk wrap!)
            movea.l 284(sp),a4          ; d_q14
            move.l  #$000007FF,d5
            peor    e8,e8,e8
            peor    e9,e9,e9
            peor    e10,e10,e10
            peor    e11,e11,e11
            peor    e12,e12,e12
            peor    e13,e13,e13
            peor    e14,e14,e14
            peor    e15,e15,e15

            moveq   #3,d1
.fb_pair:
            ; --- Even tap 0 (add) ---
            and.l   d5,d3
            lea     (a2,d3.l),a0
            load    (a0),e0
            load    8(a0),e1
            load    16(a0),e2
            load    24(a0),e3
            pmulh   (a4),e0,e4
            pmulh   8(a4),e1,e5
            pmulh   16(a4),e2,e6
            pmulh   24(a4),e3,e7
            paddw   e4,e8,e8
            paddw   e5,e9,e9
            paddw   e6,e10,e10
            paddw   e7,e11,e11
            load    32(a0),e0
            load    40(a0),e1
            load    48(a0),e2
            load    56(a0),e3
            pmulh   32(a4),e0,e4
            pmulh   40(a4),e1,e5
            pmulh   48(a4),e2,e6
            pmulh   56(a4),e3,e7
            paddw   e4,e12,e12
            paddw   e5,e13,e13
            paddw   e6,e14,e14
            paddw   e7,e15,e15

            ; --- Even tap 1 (add) ---
            addi.l  #192,d3
            and.l   d5,d3
            lea     (a2,d3.l),a0
            lea     64(a4),a4
            load    (a0),e0
            load    8(a0),e1
            load    16(a0),e2
            load    24(a0),e3
            pmulh   (a4),e0,e4
            pmulh   8(a4),e1,e5
            pmulh   16(a4),e2,e6
            pmulh   24(a4),e3,e7
            paddw   e4,e8,e8
            paddw   e5,e9,e9
            paddw   e6,e10,e10
            paddw   e7,e11,e11
            load    32(a0),e0
            load    40(a0),e1
            load    48(a0),e2
            load    56(a0),e3
            pmulh   32(a4),e0,e4
            pmulh   40(a4),e1,e5
            pmulh   48(a4),e2,e6
            pmulh   56(a4),e3,e7
            paddw   e4,e12,e12
            paddw   e5,e13,e13
            paddw   e6,e14,e14
            paddw   e7,e15,e15

            ; --- Odd tap 0 (sub) ---
            addi.l  #64,d3
            and.l   d5,d3
            lea     (a2,d3.l),a0
            lea     64(a4),a4
            load    (a0),e0
            load    8(a0),e1
            load    16(a0),e2
            load    24(a0),e3
            pmulh   (a4),e0,e4
            pmulh   8(a4),e1,e5
            pmulh   16(a4),e2,e6
            pmulh   24(a4),e3,e7
            psubw   e4,e8,e8
            psubw   e5,e9,e9
            psubw   e6,e10,e10
            psubw   e7,e11,e11
            load    32(a0),e0
            load    40(a0),e1
            load    48(a0),e2
            load    56(a0),e3
            pmulh   32(a4),e0,e4
            pmulh   40(a4),e1,e5
            pmulh   48(a4),e2,e6
            pmulh   56(a4),e3,e7
            psubw   e4,e12,e12
            psubw   e5,e13,e13
            psubw   e6,e14,e14
            psubw   e7,e15,e15

            ; --- Odd tap 1 (sub) ---
            addi.l  #192,d3
            and.l   d5,d3
            lea     (a2,d3.l),a0
            lea     64(a4),a4
            load    (a0),e0
            load    8(a0),e1
            load    16(a0),e2
            load    24(a0),e3
            pmulh   (a4),e0,e4
            pmulh   8(a4),e1,e5
            pmulh   16(a4),e2,e6
            pmulh   24(a4),e3,e7
            psubw   e4,e8,e8
            psubw   e5,e9,e9
            psubw   e6,e10,e10
            psubw   e7,e11,e11
            load    32(a0),e0
            load    40(a0),e1
            load    48(a0),e2
            load    56(a0),e3
            pmulh   32(a4),e0,e4
            pmulh   40(a4),e1,e5
            pmulh   48(a4),e2,e6
            pmulh   56(a4),e3,e7
            psubw   e4,e12,e12
            psubw   e5,e13,e13
            psubw   e6,e14,e14
            psubw   e7,e15,e15

            addi.l  #64,d3
            lea     64(a4),a4
            dbf     d1,.fb_pair

            lea     128(sp),a1
            store   e8,(a1)+
            store   e9,(a1)+
            store   e10,(a1)+
            store   e11,(a1)+
            store   e12,(a1)+
            store   e13,(a1)+
            store   e14,(a1)+
            store   e15,(a1)+

            ; --- 4. Shift << 6, Clamp, Scatter Store ---
            ; Verstecke Store-to-Load-Stall auf 128(sp) durch Vorziehen der Pointer-Updates
            movea.l 200(sp),a0          ; aktuelles pcm_dst laden
            move.l  208(sp),d0          ; pcm_stride
            add.l   d0,200(sp)          ; naechstes pcm_dst vorausberechnen
            addi.l  #128,196(sp)        ; naechstes in_ptr vorausberechnen
            lea     128(sp),a1
            move.l  212(sp),d6          ; stride_bytes
            move.l  #32767,d7
            movea.l #-32768,a5
            moveq   #7,d1
            cmpi.l  #2,d6
            bne.s   .fb_out
.fb_out_mono:
            ; 1-Branch 16-Bit Range-Check mit Fusing (move.w d0,d2 + addi.w #512,d2)
            move.w  (a1)+,d0
            move.w  d0,d2
            addi.w  #512,d2
            cmpi.w  #1023,d2
            bhi.s   .fbm_c0
            asl.w   #6,d0
.fbm_s0:    move.w  d0,(a0)+

            move.w  (a1)+,d0
            move.w  d0,d2
            addi.w  #512,d2
            cmpi.w  #1023,d2
            bhi.s   .fbm_c1
            asl.w   #6,d0
.fbm_s1:    move.w  d0,(a0)+

            move.w  (a1)+,d0
            move.w  d0,d2
            addi.w  #512,d2
            cmpi.w  #1023,d2
            bhi.s   .fbm_c2
            asl.w   #6,d0
.fbm_s2:    move.w  d0,(a0)+

            move.w  (a1)+,d0
            move.w  d0,d2
            addi.w  #512,d2
            cmpi.w  #1023,d2
            bhi.s   .fbm_c3
            asl.w   #6,d0
.fbm_s3:    move.w  d0,(a0)+
            dbra.l  d1,.fb_out_mono
            bra.w   .fb_next_t

.fbm_c0:    tst.w   d0
            spl     d2
            move.w  d7,d0
            tst.b   d2
            bne.s   .fbm_s0
            move.w  a5,d0
            bra.s   .fbm_s0
.fbm_c1:    tst.w   d0
            spl     d2
            move.w  d7,d0
            tst.b   d2
            bne.s   .fbm_s1
            move.w  a5,d0
            bra.s   .fbm_s1
.fbm_c2:    tst.w   d0
            spl     d2
            move.w  d7,d0
            tst.b   d2
            bne.s   .fbm_s2
            move.w  a5,d0
            bra.s   .fbm_s2
.fbm_c3:    tst.w   d0
            spl     d2
            move.w  d7,d0
            tst.b   d2
            bne.s   .fbm_s3
            move.w  a5,d0
            bra.s   .fbm_s3
.fb_out:
            move.w  (a1)+,d0
            ext.l   d0
            asl.l   #6,d0
            cmp.l   d7,d0
            ble.s   .fboh0
            move.l  d7,d0
.fboh0:     cmp.l   a5,d0
            bge.s   .fbol0
            move.l  a5,d0
.fbol0:     move.w  d0,(a0)
            adda.l  d6,a0

            move.w  (a1)+,d0
            ext.l   d0
            asl.l   #6,d0
            cmp.l   d7,d0
            ble.s   .fboh1
            move.l  d7,d0
.fboh1:     cmp.l   a5,d0
            bge.s   .fbol1
            move.l  a5,d0
.fbol1:     move.w  d0,(a0)
            adda.l  d6,a0

            move.w  (a1)+,d0
            ext.l   d0
            asl.l   #6,d0
            cmp.l   d7,d0
            ble.s   .fboh2
            move.l  d7,d0
.fboh2:     cmp.l   a5,d0
            bge.s   .fbol2
            move.l  a5,d0
.fbol2:     move.w  d0,(a0)
            adda.l  d6,a0

            move.w  (a1)+,d0
            ext.l   d0
            asl.l   #6,d0
            cmp.l   d7,d0
            ble.s   .fboh3
            move.l  d7,d0
.fboh3:     cmp.l   a5,d0
            bge.s   .fbol3
            move.l  a5,d0
.fbol3:     move.w  d0,(a0)
            adda.l  d6,a0

            dbf     d1,.fb_out

.fb_next_t:
            ; --- 5. Loop 18 times (in_ptr & pcm_dst wurden bereits vor .fb_out_mono aktualisiert) ---
            subq.l  #1,204(sp)
            bge.w   .fb18_loop

            movea.l 280(sp),a0
            move.l  192(sp),(a0)        ; *v_pos_ptr = vp

            adda.w  #224,sp
            movem.l (sp)+,d2-d7/a2-a6
            rts
            end
