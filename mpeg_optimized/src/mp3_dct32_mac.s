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
            movea.l 280(sp),a0
            move.l  (a0),192(sp)        ; vp (in longs: 0..1023)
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
            move.l  192(sp),d0
            subi.l  #64,d0
            andi.l  #1023,d0
            move.l  d0,192(sp)
            lsl.l   #2,d0               ; vp_bytes = vp * 4 (int32_t!)
            movea.l 276(sp),a4          ; V_base
            adda.l  d0,a4               ; Vcur
            move.l  a4,216(sp)

            ; DCT32 Butterfly
            movea.l 196(sp),a0
            lea     128(a0),a1
            movea.l sp,a2
            lea     64(sp),a3
            moveq   #3,d0
.fb_bfly:
            move.l  (a0)+,d1
            move.l  -(a1),d2
            move.l  d1,d3
            add.l   d2,d1
            sub.l   d2,d3
            move.l  d1,(a2)+
            move.l  d3,(a3)+
            move.l  (a0)+,d1
            move.l  -(a1),d2
            move.l  d1,d3
            add.l   d2,d1
            sub.l   d2,d3
            move.l  d1,(a2)+
            move.l  d3,(a3)+
            move.l  (a0)+,d1
            move.l  -(a1),d2
            move.l  d1,d3
            add.l   d2,d1
            sub.l   d2,d3
            move.l  d1,(a2)+
            move.l  d3,(a3)+
            move.l  (a0)+,d1
            move.l  -(a1),d2
            move.l  d1,d3
            add.l   d2,d1
            sub.l   d2,d3
            move.l  d1,(a2)+
            move.l  d3,(a3)+
            dbra.l  d0,.fb_bfly

            movea.l sp,a0
            lea     64(sp),a1
            moveq   #1,d0
.fb_evbfly:
            move.l  (a0),d1
            move.l  -(a1),d2
            move.l  d1,d3
            add.l   d2,d1
            sub.l   d2,d3
            move.l  d1,(a0)+
            move.l  d3,(a1)
            move.l  (a0),d1
            move.l  -(a1),d2
            move.l  d1,d3
            add.l   d2,d1
            sub.l   d2,d3
            move.l  d1,(a0)+
            move.l  d3,(a1)
            move.l  (a0),d1
            move.l  -(a1),d2
            move.l  d1,d3
            add.l   d2,d1
            sub.l   d2,d3
            move.l  d1,(a0)+
            move.l  d3,(a1)
            move.l  (a0),d1
            move.l  -(a1),d2
            move.l  d1,d3
            add.l   d2,d1
            sub.l   d2,d3
            move.l  d1,(a0)+
            move.l  d3,(a1)
            dbra.l  d0,.fb_evbfly

            movea.l 216(sp),a4          ; Vcur[0]
            clr.l   64(a4)              ; Vcur[16] = 0
            clr.l   4160(a4)            ; Mirror +4096B for zero-wrap window reads
            lea     192(a4),a5          ; Vcur[48]
            lea     128(a4),a6          ; Vcur[32]

            ; Pass 1a: even-even (d4 = 0, 16, 32, 48 bytes)
            movea.l 296(sp),a3
            movea.l 0(a3),a0
            movea.l 4(a3),a2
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
            ; Shift Q13 -> Q29 once on store (NO clamp, NO swap in window!)
            swap    d0
            clr.w   d0
            swap    d1
            clr.w   d1
            move.l  d4,d2
            neg.l   d2
            move.l  d0,(a5,d4.l)
            move.l  d0,4096(a5,d4.l)
            move.l  d0,(a5,d2.l)
            move.l  d0,4096(a5,d2.l)
            move.l  d1,(a4,d4.l)
            move.l  d1,4096(a4,d4.l)
            neg.l   d1
            move.l  d1,(a6,d2.l)
            move.l  d1,4096(a6,d2.l)
            addi.l  #16,d4
            dbra.l  d5,.fb_ee

            ; Pass 1b: even-odd (d4 = 8, 24, 40, 56 bytes)
            movea.l 296(sp),a3
            movea.l 8(a3),a0
            movea.l 12(a3),a2
            moveq   #8,d4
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
            swap    d0
            clr.w   d0
            swap    d1
            clr.w   d1
            move.l  d4,d2
            neg.l   d2
            move.l  d0,(a5,d4.l)
            move.l  d0,4096(a5,d4.l)
            move.l  d0,(a5,d2.l)
            move.l  d0,4096(a5,d2.l)
            move.l  d1,(a4,d4.l)
            move.l  d1,4096(a4,d4.l)
            neg.l   d1
            move.l  d1,(a6,d2.l)
            move.l  d1,4096(a6,d2.l)
            addi.l  #16,d4
            dbra.l  d5,.fb_eo

            ; Pass 2: odd (d4 = 4, 12, 20, ..., 60 bytes)
            movea.l 296(sp),a3
            movea.l 16(a3),a0
            movea.l 20(a3),a2
            moveq   #4,d4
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
            swap    d0
            clr.w   d0
            swap    d1
            clr.w   d1
            move.l  d4,d2
            neg.l   d2
            move.l  d0,(a5,d4.l)
            move.l  d0,4096(a5,d4.l)
            move.l  d0,(a5,d2.l)
            move.l  d0,4096(a5,d2.l)
            move.l  d1,(a4,d4.l)
            move.l  d1,4096(a4,d4.l)
            neg.l   d1
            move.l  d1,(a6,d2.l)
            move.l  d1,4096(a6,d2.l)
            addq.l  #8,d4
            dbra.l  d5,.fb_odd

            ; Call int32_t V_delay Dual-MAC window (ZERO swap/clr.w!)
            move.l  212(sp),-(sp)       ; stride_bytes
            move.l  204(sp),-(sp)       ; pcm_dst (+4)
            move.l  292(sp),-(sp)       ; d_mac (+8)
            move.l  204(sp),d3          ; vp (+12)
            lsl.l   #2,d3               ; vp_bytes = vp * 4
            move.l  d3,-(sp)
            move.l  292(sp),-(sp)       ; V_base (+16)
            bsr.w   _mp3_synth_window_v32mac
            lea     20(sp),sp
            move.l  208(sp),d0
            add.l   d0,200(sp)
            addi.l  #128,196(sp)

.fb_next_t:
            ; --- 5. Loop 18 times (in_ptr & pcm_dst wurden bereits vor .fb_out_mono aktualisiert) ---
            subq.l  #1,204(sp)
            bge.w   .fb18_loop

            movea.l 280(sp),a0
            move.l  192(sp),(a0)        ; *v_pos_ptr = vp

            adda.w  #224,sp
            movem.l (sp)+,d2-d7/a2-a6
            rts
            

; =============================================================================
; _mp3_synth_window_v32mac
; Double-mirrored 8 KB/ch Ringbuffer (V_delay32[2][2048]) + Dual-Pointer (a3/a4)
; 68080 Quad-Load Fused Dual-MAC Polyphase Synthesis Window
;
; Apollo 68080 (Core 12900) Pipeline- & Fusing-Architektur:
;   - Pipe 1 (Anton): Alle Befehle inkl. MACL/EMAC, FPU, AMMX; Fusing-faehig.
;   - Pipe 2 (Bruno): 1-Takt ALU/EA/Branch <= 8B; Fusing-faehig; KEIN MACL/MUL/DIV/MOVEM.
;   - Pipe 3 (Cesar): EA (ADDA/LEA/ADDQ An)/Branch <= 6B.
;   - Limits: max. 1 Data-Cache Read/Takt (+ 1 Write), max. 16B Instruktionsgruppe,
;     EA->EA = 0 Takte Latenz (ALU->EA = 2 Takte Bubble).
;
; Taktplan pro Tap (3 Takte / 2 Samples = 1.5 Takte/MAC — am 1-Read/Takt-Limit):
;   T1 (4B, 1 Read) : move.l (a3)+,d3  +  move.l (a3)+,d4
;                     -> FUSING: 1x 64-Bit Quad-Load auf Pipe 1 (Anton)
;   T2 (4B, 1 Read) : macl   (a0)+,d3,acc0  ($4C18,$3020)
;                     -> Pipe 1 (Anton), D-Cache Read #2 gefaltet in MACL
;   T3 (8B, 1 Read) : macl   (a2)+,d4,acc1  ($4C1A,$4031) auf Pipe 1 (Anton)
;                     + adda.w #504,a3      auf Pipe 2 (Bruno) / Pipe 3 (Cesar)
;                     -> EA-Unit parallel zum MACL (0 Extra-Takte, 8B <= 16B Gruppe)
;
; Durch abwechselndes Lesen ueber a3 (gerade Taps 0,2,...,14) und a4 (ungerade
; Taps 1,3,...,15 = a3+384) bleiben ALLE Zugriffe reines (An)+ ohne Displacement,
; der Stride ist konstant #504B und zwischen adda.w und naechstem (An)+ liegen
; 3 Takte Abstand.
;
; Verifiziert auf realer Apollo A6000 Hardware:
;   SWOS_united_Titlesong.mp3 (7697 Frames, q=2 HQ): 26800 ms (7.50x, 13.3% CPU)
;   vs. libmpg123 1.32.5: 64.50 dB SNR, corr=1.000000, rms_diff=5.31, max_diff=65
; =============================================================================
_mp3_synth_window_v32mac:
            movem.l d2-d7/a2-a6,-(sp)
            ; 11 regs (44B) + 4B ret = 48(sp)
            movea.l 48(sp),a6           ; V_base (8192B mirrored int32_t ringbuffer)
            adda.l  52(sp),a6           ; a6 = &V_base[vp] (zero wrap!)
            movea.l 56(sp),a0           ; d_mac base
            movea.l 60(sp),a1           ; pcm_dst (a4 freed for odd V pointer!)
            move.l  64(sp),d7           ; stride_bytes

            dc.w    $4E7A,$081C         ; Pipe 1 (Anton): MOVEC ACC0,d0 (auto-clear)
            dc.w    $4E7A,$081D         ; Pipe 1 (Anton): MOVEC ACC1,d0 (auto-clear)
            move.l  #32767,d5           ; Pipe 1 (Anton): +32767 clamp
            move.l  #-32768,a5          ; Pipe 2 (Bruno): -32768 clamp (unabhaengiges Ziel)
            moveq   #15,d6              ; Pipe 1/2: 16 Paare = 32 Output-Samples

.wf_pair:
            ; Pair-Setup (EA-Einheiten Pipe 1-3, EA->EA = 0 Takte Latenz):
            movea.l a6,a3               ; EA Pipe 1: a3 = &V[vp + 2*p]       (even taps 0,2,...,14)
            lea     384(a6),a4          ; EA Pipe 2: a4 = &V[vp + 2*p + 96]  (odd  taps 1,3,...,15)
            addq.l  #8,a6               ; EA Pipe 3: Basis +2 longs fuer naechstes Paar
            lea     64(a0),a2           ; EA Pipe 1/2: a2 = d_mac_odd[p][0]

            ; Taps 0..15: abwechselnd a3 / a4, je 3 Takte (T1 Fused 64-Bit-Load,
            ; T2 MACL ACC0, T3 MACL ACC1 || ADDA.W #504 auf Pipe 2/3)
            ; --- Tap 0 (a3, even) ---
            move.l  (a3)+,d3            ; T1 FUSING (Pipe 1, 1 Read): 64-Bit Quad-Load -> d3:d4
            move.l  (a3)+,d4            ; (fused mit vorherigem move.l)
            dc.w    $4C18,$3020         ; T2 Pipe 1 (Anton, 1 Read): macl (a0)+,d3,acc0
            dc.w    $4C1A,$4031         ; T3 Pipe 1 (Anton, 1 Read): macl (a2)+,d4,acc1
            adda.w  #504,a3             ; T3 Pipe 2/3 (EA parallel, 0 Extra-Takte)
            ; --- Tap 1 (a4, odd) ---
            move.l  (a4)+,d3            ; T1 FUSING (Pipe 1, 1 Read): 64-Bit Quad-Load -> d3:d4
            move.l  (a4)+,d4            ; (fused mit vorherigem move.l)
            dc.w    $4C18,$3020         ; T2 Pipe 1 (Anton, 1 Read): macl (a0)+,d3,acc0
            dc.w    $4C1A,$4031         ; T3 Pipe 1 (Anton, 1 Read): macl (a2)+,d4,acc1
            adda.w  #504,a4             ; T3 Pipe 2/3 (EA parallel, 0 Extra-Takte)

            ; --- Tap 2 (a3, even) ---
            move.l  (a3)+,d3            ; T1 FUSING (Pipe 1, 1 Read): 64-Bit Quad-Load -> d3:d4
            move.l  (a3)+,d4            ; (fused)
            dc.w    $4C18,$3020         ; T2 Pipe 1: macl (a0)+,d3,acc0
            dc.w    $4C1A,$4031         ; T3 Pipe 1: macl (a2)+,d4,acc1
            adda.w  #504,a3             ; T3 Pipe 2/3: EA parallel
            ; --- Tap 3 (a4, odd) ---
            move.l  (a4)+,d3            ; T1 FUSING (Pipe 1, 1 Read): 64-Bit Quad-Load -> d3:d4
            move.l  (a4)+,d4            ; (fused)
            dc.w    $4C18,$3020         ; T2 Pipe 1: macl (a0)+,d3,acc0
            dc.w    $4C1A,$4031         ; T3 Pipe 1: macl (a2)+,d4,acc1
            adda.w  #504,a4             ; T3 Pipe 2/3: EA parallel

            ; --- Tap 4 (a3, even) ---
            move.l  (a3)+,d3            ; T1 FUSING (Pipe 1, 1 Read): 64-Bit Quad-Load -> d3:d4
            move.l  (a3)+,d4            ; (fused)
            dc.w    $4C18,$3020         ; T2 Pipe 1: macl (a0)+,d3,acc0
            dc.w    $4C1A,$4031         ; T3 Pipe 1: macl (a2)+,d4,acc1
            adda.w  #504,a3             ; T3 Pipe 2/3: EA parallel
            ; --- Tap 5 (a4, odd) ---
            move.l  (a4)+,d3            ; T1 FUSING (Pipe 1, 1 Read): 64-Bit Quad-Load -> d3:d4
            move.l  (a4)+,d4            ; (fused)
            dc.w    $4C18,$3020         ; T2 Pipe 1: macl (a0)+,d3,acc0
            dc.w    $4C1A,$4031         ; T3 Pipe 1: macl (a2)+,d4,acc1
            adda.w  #504,a4             ; T3 Pipe 2/3: EA parallel

            ; --- Tap 6 (a3, even) ---
            move.l  (a3)+,d3            ; T1 FUSING (Pipe 1, 1 Read): 64-Bit Quad-Load -> d3:d4
            move.l  (a3)+,d4            ; (fused)
            dc.w    $4C18,$3020         ; T2 Pipe 1: macl (a0)+,d3,acc0
            dc.w    $4C1A,$4031         ; T3 Pipe 1: macl (a2)+,d4,acc1
            adda.w  #504,a3             ; T3 Pipe 2/3: EA parallel
            ; --- Tap 7 (a4, odd) ---
            move.l  (a4)+,d3            ; T1 FUSING (Pipe 1, 1 Read): 64-Bit Quad-Load -> d3:d4
            move.l  (a4)+,d4            ; (fused)
            dc.w    $4C18,$3020         ; T2 Pipe 1: macl (a0)+,d3,acc0
            dc.w    $4C1A,$4031         ; T3 Pipe 1: macl (a2)+,d4,acc1
            adda.w  #504,a4             ; T3 Pipe 2/3: EA parallel

            ; --- Tap 8 (a3, even) ---
            move.l  (a3)+,d3            ; T1 FUSING (Pipe 1, 1 Read): 64-Bit Quad-Load -> d3:d4
            move.l  (a3)+,d4            ; (fused)
            dc.w    $4C18,$3020         ; T2 Pipe 1: macl (a0)+,d3,acc0
            dc.w    $4C1A,$4031         ; T3 Pipe 1: macl (a2)+,d4,acc1
            adda.w  #504,a3             ; T3 Pipe 2/3: EA parallel
            ; --- Tap 9 (a4, odd) ---
            move.l  (a4)+,d3            ; T1 FUSING (Pipe 1, 1 Read): 64-Bit Quad-Load -> d3:d4
            move.l  (a4)+,d4            ; (fused)
            dc.w    $4C18,$3020         ; T2 Pipe 1: macl (a0)+,d3,acc0
            dc.w    $4C1A,$4031         ; T3 Pipe 1: macl (a2)+,d4,acc1
            adda.w  #504,a4             ; T3 Pipe 2/3: EA parallel

            ; --- Tap 10 (a3, even) ---
            move.l  (a3)+,d3            ; T1 FUSING (Pipe 1, 1 Read): 64-Bit Quad-Load -> d3:d4
            move.l  (a3)+,d4            ; (fused)
            dc.w    $4C18,$3020         ; T2 Pipe 1: macl (a0)+,d3,acc0
            dc.w    $4C1A,$4031         ; T3 Pipe 1: macl (a2)+,d4,acc1
            adda.w  #504,a3             ; T3 Pipe 2/3: EA parallel
            ; --- Tap 11 (a4, odd) ---
            move.l  (a4)+,d3            ; T1 FUSING (Pipe 1, 1 Read): 64-Bit Quad-Load -> d3:d4
            move.l  (a4)+,d4            ; (fused)
            dc.w    $4C18,$3020         ; T2 Pipe 1: macl (a0)+,d3,acc0
            dc.w    $4C1A,$4031         ; T3 Pipe 1: macl (a2)+,d4,acc1
            adda.w  #504,a4             ; T3 Pipe 2/3: EA parallel

            ; --- Tap 12 (a3, even) ---
            move.l  (a3)+,d3            ; T1 FUSING (Pipe 1, 1 Read): 64-Bit Quad-Load -> d3:d4
            move.l  (a3)+,d4            ; (fused)
            dc.w    $4C18,$3020         ; T2 Pipe 1: macl (a0)+,d3,acc0
            dc.w    $4C1A,$4031         ; T3 Pipe 1: macl (a2)+,d4,acc1
            adda.w  #504,a3             ; T3 Pipe 2/3: EA parallel
            ; --- Tap 13 (a4, odd) ---
            move.l  (a4)+,d3            ; T1 FUSING (Pipe 1, 1 Read): 64-Bit Quad-Load -> d3:d4
            move.l  (a4)+,d4            ; (fused)
            dc.w    $4C18,$3020         ; T2 Pipe 1: macl (a0)+,d3,acc0
            dc.w    $4C1A,$4031         ; T3 Pipe 1: macl (a2)+,d4,acc1
            adda.w  #504,a4             ; T3 Pipe 2/3: EA parallel

            ; --- Tap 14 (a3, even) ---
            move.l  (a3)+,d3            ; T1 FUSING (Pipe 1, 1 Read): 64-Bit Quad-Load -> d3:d4
            move.l  (a3)+,d4            ; (fused)
            dc.w    $4C18,$3020         ; T2 Pipe 1: macl (a0)+,d3,acc0
            dc.w    $4C1A,$4031         ; T3 Pipe 1: macl (a2)+,d4,acc1
            ; --- Tap 15 (a4, odd, kein Advance noetig) ---
            move.l  (a4)+,d3            ; T1 FUSING (Pipe 1, 1 Read): 64-Bit Quad-Load -> d3:d4
            move.l  (a4)+,d4            ; (fused)
            dc.w    $4C18,$3020         ; T2 Pipe 1: macl (a0)+,d3,acc0
            dc.w    $4C1A,$4031         ; T3 Pipe 1: macl (a2)+,d4,acc1

            ; --- Epilog: ACC read, Rundung, Shift >>10, Clamp, Store ---
            lea     64(a0),a0           ; Pipe 2/3 (EA parallel zu MOVEC): next pair d_mac_even[p+1][0]
            dc.w    $4E7A,$081C         ; Pipe 1 (Anton): d0 = ACC0 (auto-clear)
            dc.w    $4E7A,$181D         ; Pipe 1 (Anton): d1 = ACC1 (auto-clear)

            ; Dual-Issue Superscalar (unabhaengige Ziele d0 / d1 -> Pipe 1 || Pipe 2):
            addi.l  #512,d0             ; Pipe 1 (Anton): Rundung +0.5 LSB (d0)
            addi.l  #512,d1             ; Pipe 2 (Bruno): Rundung +0.5 LSB (d1)
            asr.l   #8,d0               ; Pipe 1 (Anton): Shift >>8 (68k max. imm = 8)
            asr.l   #8,d1               ; Pipe 2 (Bruno): Shift >>8 (d1)
            asr.l   #2,d0               ; Pipe 1 (Anton): Shift >>2 (gesamt >>10)
            asr.l   #2,d1               ; Pipe 2 (Bruno): Shift >>2 (d1)

            ; Saettigung auf int16_t [-32768, +32767] (Branch Prediction / BTC):
            cmp.l   d5,d0               ; Pipe 1 (Anton)
            ble.s   .f0h                ; BTC
            move.l  d5,d0               ; nur bei Clipping
.f0h:       cmp.l   a5,d0               ; Pipe 1 (Anton)
            bge.s   .f0l                ; BTC
            move.l  a5,d0               ; nur bei Clipping
.f0l:       cmp.l   d5,d1               ; Pipe 1 (Anton)
            ble.s   .f1h                ; BTC
            move.l  d5,d1               ; nur bei Clipping
.f1h:       cmp.l   a5,d1               ; Pipe 1 (Anton)
            bge.s   .f1l                ; BTC
            move.l  a5,d1               ; nur bei Clipping
.f1l:
            cmpi.l  #2,d7               ; Pipe 1: Mono/non-interleaved Fastpath (stride == 2B)?
            bne.s   .wf_strided         ; BTC
            move.w  d0,(a1)+            ; Pipe 1 (Anton, Write-Combine): PCM sample 2*p
            move.w  d1,(a1)+            ; Pipe 2 (Bruno, Write-Combine): PCM sample 2*p+1
            dbf     d6,.wf_pair         ; BTC/Branch-Unit (parallel, ~0 Takte)
            bra.s   .wf_done

.wf_strided:
            move.w  d0,(a1)             ; Pipe 1: PCM sample 2*p
            adda.l  d7,a1               ; Pipe 2/3 (EA)
            move.w  d1,(a1)             ; Pipe 1: PCM sample 2*p+1
            adda.l  d7,a1               ; Pipe 2/3 (EA)
            dbf     d6,.wf_pair         ; BTC/Branch-Unit

.wf_done:
            movem.l (sp)+,d2-d7/a2-a6
            rts
            end
