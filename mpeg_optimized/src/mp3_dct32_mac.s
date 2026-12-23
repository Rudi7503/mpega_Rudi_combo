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

                        ; --- 3. Full 16-bit precision 512-tap Direct Window (32-bit Q25 -> round >> 10) ---
            move.l  212(sp),-(sp)       ; stride_bytes
            move.l  204(sp),-(sp)       ; pcm_dst (shifted +4)
            move.l  292(sp),-(sp)       ; d_q14 (shifted +8)
            move.l  204(sp),d3          ; vp (shifted +12)
            add.l   d3,d3               ; vp_bytes
            move.l  d3,-(sp)
            move.l  292(sp),-(sp)       ; V_base (shifted +16)
            bsr.w   _mp3_synth_window_hq
            lea     20(sp),sp
            move.l  208(sp),d0          ; pcm_stride
            add.l   d0,200(sp)          ; next pcm_dst
            addi.l  #128,196(sp)        ; next in_ptr

.fb_next_t:
            ; --- 5. Loop 18 times (in_ptr & pcm_dst wurden bereits vor .fb_out_mono aktualisiert) ---
            subq.l  #1,204(sp)
            bge.w   .fb18_loop

            movea.l 280(sp),a0
            move.l  192(sp),(a0)        ; *v_pos_ptr = vp

            adda.w  #224,sp
            movem.l (sp)+,d2-d7/a2-a6
            rts
            
_mp3_synth_window_hq:
            movem.l d2-d7/a2-a6,-(sp)
            suba.w  #64,sp              ; 16 pre-wrapped V row pointers
            ; 11 regs (44B) + 64B + 4B ret = 112(sp)
            movea.l 112(sp),a2          ; V_base (2048B ringbuffer)
            move.l  116(sp),d2          ; vp_bytes (0..2046)
            movea.l 120(sp),a3          ; d_q14 base (512 shorts = 1024B)
            movea.l 124(sp),a0          ; pcm_dst
            move.l  128(sp),d7          ; stride_bytes
            movea.l d7,a4               ; a4 = stride_bytes

            ; Precompute all 16 wrapped V row base pointers once
            move.l  #$000007FF,d5
            movea.l sp,a1
            moveq   #3,d1
.pre_loop:
            and.l   d5,d2
            lea     (a2,d2.l),a5
            move.l  a5,(a1)+            ; even0
            addi.l  #192,d2
            and.l   d5,d2
            lea     (a2,d2.l),a5
            move.l  a5,(a1)+            ; even1
            addi.l  #64,d2
            and.l   d5,d2
            lea     (a2,d2.l),a5
            move.l  a5,(a1)+            ; odd0
            addi.l  #192,d2
            and.l   d5,d2
            lea     (a2,d2.l),a5
            move.l  a5,(a1)+            ; odd1
            addi.l  #64,d2
            dbf     d1,.pre_loop

            move.l  #32767,a5           ; +32767 clamp
            move.l  #-32768,a6          ; -32768 clamp
            moveq   #7,d3               ; 8 chunks of 4 samples = 32 output samples

.chunk_loop:
            moveq   #0,d4               ; sum[j+0]
            moveq   #0,d5               ; sum[j+1]
            moveq   #0,d6               ; sum[j+2]
            moveq   #0,d7               ; sum[j+3]
            movea.l sp,a1               ; reset V row table pointer
            move.l  a3,-(sp)            ; save chunk d_q14 base
            moveq   #3,d2               ; 4 pairs x 4 taps = 16 taps

.tap_pair:
            ; --- even tap 0 (+) ---
            movea.l (a1)+,a2
            move.w  (a2)+,d0
            move.w  (a2)+,d1
            muls.w  (a3)+,d0
            muls.w  (a3)+,d1
            add.l   d0,d4
            add.l   d1,d5
            move.w  (a2)+,d0
            move.w  (a2),d1
            muls.w  (a3)+,d0
            muls.w  (a3)+,d1
            add.l   d0,d6
            add.l   d1,d7
            lea     56(a3),a3           ; +64 total (-8 from auto-inc)

            ; --- even tap 1 (+) ---
            movea.l (a1)+,a2
            move.w  (a2)+,d0
            move.w  (a2)+,d1
            muls.w  (a3)+,d0
            muls.w  (a3)+,d1
            add.l   d0,d4
            add.l   d1,d5
            move.w  (a2)+,d0
            move.w  (a2),d1
            muls.w  (a3)+,d0
            muls.w  (a3)+,d1
            add.l   d0,d6
            add.l   d1,d7
            lea     56(a3),a3

            ; --- odd tap 0 (-) ---
            movea.l (a1)+,a2
            move.w  (a2)+,d0
            move.w  (a2)+,d1
            muls.w  (a3)+,d0
            muls.w  (a3)+,d1
            sub.l   d0,d4
            sub.l   d1,d5
            move.w  (a2)+,d0
            move.w  (a2),d1
            muls.w  (a3)+,d0
            muls.w  (a3)+,d1
            sub.l   d0,d6
            sub.l   d1,d7
            lea     56(a3),a3

            ; --- odd tap 1 (-) ---
            movea.l (a1)+,a2
            move.w  (a2)+,d0
            move.w  (a2)+,d1
            muls.w  (a3)+,d0
            muls.w  (a3)+,d1
            sub.l   d0,d4
            sub.l   d1,d5
            move.w  (a2)+,d0
            move.w  (a2),d1
            muls.w  (a3)+,d0
            muls.w  (a3)+,d1
            sub.l   d0,d6
            sub.l   d1,d7
            lea     56(a3),a3

            dbf     d2,.tap_pair

            movea.l (sp)+,a3            ; restore chunk d_q14 base
            addq.l  #8,a3               ; advance d_q14 by 4 shorts (8 bytes)

            ; Advance all 16 V row pointers by +8 bytes for next chunk
            movea.l sp,a1
            addq.l  #8,(a1)+
            addq.l  #8,(a1)+
            addq.l  #8,(a1)+
            addq.l  #8,(a1)+
            addq.l  #8,(a1)+
            addq.l  #8,(a1)+
            addq.l  #8,(a1)+
            addq.l  #8,(a1)+
            addq.l  #8,(a1)+
            addq.l  #8,(a1)+
            addq.l  #8,(a1)+
            addq.l  #8,(a1)+
            addq.l  #8,(a1)+
            addq.l  #8,(a1)+
            addq.l  #8,(a1)+
            addq.l  #8,(a1)

            ; Wait - check stack offset: sp was popped above! Now use d0/d1 for rounding!
            ; Round & shift Q27 -> Q15: (sum + 2048) >> 12
            addi.l  #2048,d4
            addi.l  #2048,d5
            asr.l   #8,d4
            asr.l   #8,d5
            asr.l   #4,d4
            asr.l   #4,d5
            cmp.l   a5,d4
            ble.s   .c0h
            move.l  a5,d4
.c0h:       cmp.l   a6,d4
            bge.s   .c0l
            move.l  a6,d4
.c0l:       cmp.l   a5,d5
            ble.s   .c1h
            move.l  a5,d5
.c1h:       cmp.l   a6,d5
            bge.s   .c1l
            move.l  a6,d5
.c1l:
            addi.l  #2048,d6
            addi.l  #2048,d7
            asr.l   #8,d6
            asr.l   #8,d7
            asr.l   #4,d6
            asr.l   #4,d7
            cmp.l   a5,d6
            ble.s   .c2h
            move.l  a5,d6
.c2h:       cmp.l   a6,d6
            bge.s   .c2l
            move.l  a6,d6
.c2l:       cmp.l   a5,d7
            ble.s   .c3h
            move.l  a5,d7
.c3h:       cmp.l   a6,d7
            bge.s   .c3l
            move.l  a6,d7
.c3l:
            cmpa.w  #2,a4
            bne.s   .out_strided
            move.w  d4,(a0)+
            move.w  d5,(a0)+
            move.w  d6,(a0)+
            move.w  d7,(a0)+
            dbf     d3,.chunk_loop
            bra.s   .done

.out_strided:
            move.w  d4,(a0)
            adda.l  a4,a0
            move.w  d5,(a0)
            adda.l  a4,a0
            move.w  d6,(a0)
            adda.l  a4,a0
            move.w  d7,(a0)
            adda.l  a4,a0
            dbf     d3,.chunk_loop

.done:
            adda.w  #64,sp
            movem.l (sp)+,d2-d7/a2-a6
            rts
            end
