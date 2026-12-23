; ac3_misc_asm.s
; Pure 68080 assembly routines for AC-3 downmix (5.1->2.0/Dolby),
; stereo rematrixing, and Q30->int16 stereo PCM conversion.
; vasmm68k_mot -Fhunk -m68080 -opt-speed

            section code,code

            xdef    _ac3_mix32to2_asm
            xdef    _ac3_mix32toS_asm
            xdef    _ac3_rematrix_band_asm
            xdef    _ac3_q30_to_s16_stereo_asm

; void ac3_mix32to2_asm(int32_t *samples);
; samples[0..255]=L, [256..511]=C, [512..767]=R, [768..1023]=Ls, [1024..1279]=Rs
; Out: L = L + C + Ls, R = C + R + Rs
_ac3_mix32to2_asm:
            movem.l d2-d3/a2-a4,-(sp)
            movea.l 24(sp),a0           ; L  (offset 0)
            lea     1024(a0),a1         ; C  (offset 256*4)
            lea     1024(a1),a2         ; R  (offset 512*4)
            lea     1024(a2),a3         ; Ls (offset 768*4)
            lea     1024(a3),a4         ; Rs (offset 1024*4)
            move.w  #255,d3

.m32_loop:
            move.l  (a1)+,d0            ; C
            move.l  d0,d1
            add.l   (a3)+,d1            ; C + Ls
            add.l   d1,(a0)+            ; L += C + Ls
            add.l   (a2)+,d0            ; C + R
            add.l   (a4)+,d0            ; C + R + Rs
            move.l  d0,-4(a1)           ; samples[i+256] = C + R + Rs
            dbra    d3,.m32_loop

            movem.l (sp)+,d2-d3/a2-a4
            rts

; void ac3_mix32toS_asm(int32_t *samples);
; Out: L = L + C - (Ls+Rs), R = R + C + (Ls+Rs)
_ac3_mix32toS_asm:
            movem.l d2-d3/a2-a4,-(sp)
            movea.l 24(sp),a0           ; L
            lea     1024(a0),a1         ; C
            lea     1024(a1),a2         ; R
            lea     1024(a2),a3         ; Ls
            lea     1024(a3),a4         ; Rs
            move.w  #255,d3

.m32s_loop:
            move.l  (a1)+,d0            ; C
            move.l  (a3)+,d1            ; Ls
            add.l   (a4)+,d1            ; surround = Ls + Rs
            move.l  d0,d2
            sub.l   d1,d2               ; C - surround
            add.l   d2,(a0)+            ; L += C - surround
            add.l   (a2)+,d0            ; C + R
            add.l   d1,d0               ; C + R + surround
            move.l  d0,-4(a1)           ; samples[i+256]
            dbra    d3,.m32s_loop

            movem.l (sp)+,d2-d3/a2-a4
            rts

; void ac3_rematrix_band_asm(int32_t *L, int32_t *R, int32_t count);
_ac3_rematrix_band_asm:
            movem.l d2-d3,-(sp)
            movea.l 12(sp),a0           ; L
            movea.l 16(sp),a1           ; R
            move.l  20(sp),d3           ; count
            subq.l  #1,d3
            blt.s   .rm_done

.rm_loop:
            move.l  (a0),d0             ; tmp0 = L[j]
            move.l  (a1),d1             ; tmp1 = R[j]
            move.l  d0,d2
            add.l   d1,d2
            move.l  d2,(a0)+            ; L[j] = tmp0 + tmp1
            sub.l   d1,d0
            move.l  d0,(a1)+            ; R[j] = tmp0 - tmp1
            dbra.l  d3,.rm_loop

.rm_done:
            movem.l (sp)+,d2-d3
            rts

; void ac3_q30_to_s16_stereo_asm(const int32_t *L, const int32_t *R,
;                                int16_t *out, int32_t count);
_ac3_q30_to_s16_stereo_asm:
            movem.l d2-d4/a2,-(sp)
            ; 4 regs = 16B + 4B ret = 20(sp)
            movea.l 20(sp),a0           ; L
            movea.l 24(sp),a1           ; R
            movea.l 28(sp),a2           ; out (int16_t interleaved)
            move.l  32(sp),d4           ; count
            subq.l  #1,d4
            blt.s   .pcm_done
            moveq   #15,d2
            move.l  #32767,d3

.pcm_loop:
            ; Left
            move.l  (a0)+,d0
            asr.l   d2,d0
            cmp.l   d3,d0
            ble.s   .l_lo
            move.w  d3,d0
            bra.s   .l_ok
.l_lo:
            cmp.l   #-32768,d0
            bge.s   .l_ok
            move.w  #-32768,d0
.l_ok:
            move.w  d0,(a2)+

            ; Right
            move.l  (a1)+,d0
            asr.l   d2,d0
            cmp.l   d3,d0
            ble.s   .r_lo
            move.w  d3,d0
            bra.s   .r_ok
.r_lo:
            cmp.l   #-32768,d0
            bge.s   .r_ok
            move.w  #-32768,d0
.r_ok:
            move.w  d0,(a2)+

            dbra.l  d4,.pcm_loop

.pcm_done:
            movem.l (sp)+,d2-d4/a2
            rts
