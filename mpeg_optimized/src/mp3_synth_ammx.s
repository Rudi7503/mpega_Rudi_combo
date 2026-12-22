; mp3_synth_ammx.s
; Apollo 68080 AMMX MP3 Synthesis Window (cdecl)
; vasmm68k_mot -Fhunk -m68080 -opt-speed
;
; Enthaelt zwei AMMX-Varianten fuer das 512-Tap-Polyphase-Windowing (D_q14 * V):
;   - _mp3_synth_window_ammx        : klassisch ueber vorbereiteten U_q13-Puffer
;   - _mp3_synth_window_direct_ammx : liest direkt aus dem V_delay-Ringpuffer
;     (eliminiert U_q13-Kopie und skalare Vorzeichenwechsel; im Produktiv-Build
;      durch die integrierte 16-E-Register-Variante in mp3_dct32_mac.s abgeloest).

            section code,code

            xdef    _mp3_synth_window_ammx
            xdef    _mp3_synth_window_direct_ammx

_mp3_synth_window_ammx:
            movem.l a2-a4,-(sp)
            move.l  16(sp),a2           ; a2 = u_q13 base
            move.l  20(sp),a3           ; a3 = d_q14 base
            move.l  24(sp),a0           ; a0 = pcm32_out base
            moveq   #7,d0
.chunk_loop:
            peor    e2,e2,e2
            move.l  a2,a1
            move.l  a3,a4
            moveq   #15,d1
.tap_loop:
            load    (a1),e0
            pmulh   (a4),e0,e1
            paddw   e1,e2,e2
            adda.w  #64,a1
            adda.w  #64,a4
            dbf     d1,.tap_loop
            store   e2,(a0)+
            addq.w  #8,a2
            addq.w  #8,a3
            dbf     d0,.chunk_loop
            movem.l (sp)+,a2-a4
            rts

; void mp3_synth_window_direct_ammx(const int16_t *V_base, int vp,
;                                   const int16_t *d_q14, int16_t *pcm_dst, int channels);
; Eliminates 1KB U_q13 copy, 256 scalar negations, pcm32 buffer, and C clamp/scatter loop!
_mp3_synth_window_direct_ammx:
            movem.l d2-d7/a2-a5,-(sp)
            suba.w  #64,sp              ; 64-byte scratch for 32 int16_t (no store-to-load stall!)
            ; 10 regs (40B) + 64B + 4B ret = 108(sp)
            move.l  108(sp),a2          ; a2 = V_base (2048 bytes ringbuffer)
            move.l  112(sp),d2          ; d2 = vp (in shorts)
            add.l   d2,d2               ; d2 = vp_bytes (0..2046)
            move.l  116(sp),a3          ; a3 = d_q14 base
            move.l  120(sp),a0          ; a0 = pcm_dst (saved for pass 2)
            move.l  124(sp),d6          ; d6 = channels
            add.l   d6,d6               ; d6 = stride in bytes (channels * 2)

            movea.l sp,a1               ; a1 = scratch pcm32[0]
            move.l  #$000007FF,d5       ; ringbuffer byte mask (2048 - 1)
            moveq   #0,d4               ; chunk_off = 0, 8, 16, ..., 56

.d_chunk_loop:
            peor    e2,e2,e2            ; acc[4] = 0
            move.l  d2,d3               ; d3 = vp_bytes
            add.l   d4,d3               ; d3 = vp_bytes + chunk_off
            move.l  a3,a4               ; a4 = d_q14 + chunk_off
            moveq   #3,d1               ; 4 pairs of (even i, odd i) = i 0..7

.d_pair_loop:
            ; --- Even i (add) ---
            and.l   d5,d3
            load    (a2,d3.l),e0
            pmulh   (a4),e0,e1
            paddw   e1,e2,e2

            addi.l  #192,d3
            and.l   d5,d3
            load    (a2,d3.l),e0
            pmulh   64(a4),e0,e1
            paddw   e1,e2,e2

            ; --- Odd i (sub, replaces scalar negation of 32+32 shorts!) ---
            addi.l  #64,d3              ; net +256 from start of even i
            and.l   d5,d3
            load    (a2,d3.l),e0
            pmulh   128(a4),e0,e1
            psubw   e1,e2,e2

            addi.l  #192,d3
            and.l   d5,d3
            load    (a2,d3.l),e0
            pmulh   192(a4),e0,e1
            psubw   e1,e2,e2

            addi.l  #64,d3              ; advance to next even i (+512 total)
            lea     256(a4),a4          ; advance d_q14 by 4 * 64 bytes
            dbf     d1,.d_pair_loop

            store   e2,(a1)+
            addq.l  #8,d4               ; chunk_off += 8
            addq.l  #8,a3               ; d_q14 base += 8
            cmpi.l  #64,d4
            blt.s   .d_chunk_loop

            ; Pass 2: shift << 6, clamp [-32768, 32767], scatter store (unrolled 4x)
            movea.l sp,a1
            move.l  #32767,d7
            movea.l #-32768,a5
            moveq   #7,d1
.d_out_loop:
            move.w  (a1)+,d0
            ext.l   d0
            asl.l   #6,d0
            cmp.l   d7,d0
            ble.s   .ok_h0
            move.l  d7,d0
.ok_h0:     cmp.l   a5,d0
            bge.s   .ok_l0
            move.l  a5,d0
.ok_l0:     move.w  d0,(a0)
            adda.l  d6,a0

            move.w  (a1)+,d0
            ext.l   d0
            asl.l   #6,d0
            cmp.l   d7,d0
            ble.s   .ok_h1
            move.l  d7,d0
.ok_h1:     cmp.l   a5,d0
            bge.s   .ok_l1
            move.l  a5,d0
.ok_l1:     move.w  d0,(a0)
            adda.l  d6,a0

            move.w  (a1)+,d0
            ext.l   d0
            asl.l   #6,d0
            cmp.l   d7,d0
            ble.s   .ok_h2
            move.l  d7,d0
.ok_h2:     cmp.l   a5,d0
            bge.s   .ok_l2
            move.l  a5,d0
.ok_l2:     move.w  d0,(a0)
            adda.l  d6,a0

            move.w  (a1)+,d0
            ext.l   d0
            asl.l   #6,d0
            cmp.l   d7,d0
            ble.s   .ok_h3
            move.l  d7,d0
.ok_h3:     cmp.l   a5,d0
            bge.s   .ok_l3
            move.l  a5,d0
.ok_l3:     move.w  d0,(a0)
            adda.l  d6,a0

            dbf     d1,.d_out_loop

            adda.w  #64,sp
            movem.l (sp)+,d2-d7/a2-a5
            rts

            end
