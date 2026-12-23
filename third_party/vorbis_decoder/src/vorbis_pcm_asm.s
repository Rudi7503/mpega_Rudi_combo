; vorbis_pcm_asm.s - Fast 68080 Vorbis int32_t -> int16_t PCM converter (>> 9 + clip)
; void vorbis_pcm_stereo_asm(const ogg_int32_t *sl, const ogg_int32_t *sr,
;                            WORD *out_l, WORD *out_r, int count);
;   4(sp)  = sl
;   8(sp)  = sr
;   12(sp) = out_l
;   16(sp) = out_r
;   20(sp) = count

        XDEF    _vorbis_pcm_stereo_asm

        section .text,code

_vorbis_pcm_stereo_asm:
        movem.l d2-d4/a2-a3,-(sp)
        ; 5 regs = 20B + 4B ret = 24(sp)
        movea.l 24(sp),a0       ; sl
        movea.l 28(sp),a1       ; sr
        movea.l 32(sp),a2       ; out_l
        movea.l 36(sp),a3       ; out_r
        move.l  40(sp),d0       ; count
        ble.s   .done

        move.l  #32767,d3
        move.l  #-32768,d4
        subq.l  #1,d0
.loop:
        move.l  (a0)+,d1
        asr.l   #8,d1
        asr.l   #1,d1
        cmp.l   d3,d1
        ble.s   .l_hi_ok
        move.l  d3,d1
        bra.s   .l_done
.l_hi_ok:
        cmp.l   d4,d1
        bge.s   .l_done
        move.l  d4,d1
.l_done:
        move.w  d1,(a2)+

        move.l  (a1)+,d2
        asr.l   #8,d2
        asr.l   #1,d2
        cmp.l   d3,d2
        ble.s   .r_hi_ok
        move.l  d3,d2
        bra.s   .r_done
.r_hi_ok:
        cmp.l   d4,d2
        bge.s   .r_done
        move.l  d4,d2
.r_done:
        move.w  d2,(a3)+

        dbra    d0,.loop
.done:
        movem.l (sp)+,d2-d4/a2-a3
        rts
