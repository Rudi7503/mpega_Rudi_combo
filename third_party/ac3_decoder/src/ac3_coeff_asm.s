; ac3_coeff_asm.s
; Pure 68080 assembly implementation of liba52 coeff_get() & coeff_get_coupling()
; Zero function calls, register-resident bitstream (a3=ptr, d6=word, d7=left)
; Optimizations:
;   - Batch-zero fast path for consecutive bapi == 0 (when dither == 0)
;   - Straight-line 3x burst emit for q1 (-1) and q2 (-2) inside same band
;   - Straight-line 2x burst emit for q4 (-3) inside same band
;   - Zero memory traffic on q1/q2/q4 caches during burst runs
; vasmm68k_mot -Fhunk -m68080 -opt-speed

            section code,code

            xdef    _ac3_coeff_get_asm
            xdef    _ac3_coeff_get_coupling_asm

; Helper macro: emit coeff from sign-extended int32 t in d0
; Uses d0, d1, d5 (level), (a1)+ (exp), (a0)+ (coeff)
EMIT_ONE    MACRO
            muls.l  d5,d1:d0            ; d1:d0 = t * level (64-bit)
            swap    d1
            swap    d0
            move.w  d0,d1               ; d1 = (t * level) >> 16
            moveq   #0,d0
            move.b  (a1)+,d0            ; exp[i]
            subq.l  #5,d0               ; shift = exp[i] - 5
            bge.s   .sr\@
            neg.l   d0
            lsl.l   d0,d1
            bra.s   .st\@
.sr\@:
            asr.l   d0,d1
.st\@:
            move.l  d1,(a0)+
            ENDM

; void ac3_coeff_get_asm(
;     int32_t         *coeff,   ; 48(sp) -> a0
;     const uint8_t   *exp,     ; 52(sp) -> a1
;     const int8_t    *bap,     ; 56(sp) -> a2
;     ac3_coeff_ctx_t *ctx,     ; 60(sp) -> a5
;     const ac3_qtab_t *qtab,   ; 64(sp) -> a4
;     int32_t          level,   ; 68(sp) -> d5
;     int32_t          dither,  ; 72(sp) -> d3
;     int32_t          end      ; 76(sp) -> d4
; );
_ac3_coeff_get_asm:
            movem.l d2-d7/a2-a6,-(sp)
            movea.l 48(sp),a0           ; coeff
            movea.l 52(sp),a1           ; exp
            movea.l 56(sp),a2           ; bap
            movea.l 60(sp),a5           ; ctx
            movea.l 64(sp),a4           ; qtab
            move.l  68(sp),d5           ; level
            move.l  72(sp),d3           ; dither
            move.l  76(sp),d4           ; end
            subq.l  #1,d4
            blt.w   .done

            movea.l 24(a5),a3           ; bs_ptr
            move.l  28(a5),d6           ; bs_word
            move.l  32(a5),d7           ; bs_left

.loop:
            move.b  (a2)+,d0            ; bapi = *bap++
            beq.s   .case_0
.dispatch_nz:
            cmp.b   #-1,d0
            beq.s   .case_m1
            cmp.b   #-2,d0
            beq.w   .case_m2
            cmp.b   #3,d0
            beq.w   .case_3
            cmp.b   #-3,d0
            beq.w   .case_m3
            cmp.b   #4,d0
            beq.w   .case_4
            bra.w   .case_default

; ------------------------------------------------------------------
; bapi == 0: batch-zero fast path or dither
; ------------------------------------------------------------------
.case_0:
            tst.l   d3
            bne.s   .do_dither
.c0_zero_loop:
            clr.l   (a0)+
            addq.l  #1,a1
            subq.l  #1,d4
            blt.w   .save_exit
            move.b  (a2)+,d0
            beq.s   .c0_zero_loop
            bra.s   .dispatch_nz

.do_dither:
            moveq   #0,d0
            move.w  10(a5),d0           ; lfsr_state
            move.w  d0,d1
            lsr.w   #8,d0
            lsl.w   #8,d1
            movea.l 40(a4),a6           ; dither_lut
            add.w   d0,d0
            move.w  (a6,d0.w),d0
            eor.w   d1,d0
            move.w  d0,10(a5)
            ext.l   d0
            move.l  d0,d1
            add.l   d0,d0
            add.l   d1,d0
            asr.l   #2,d0
            EMIT_ONE
            dbra.l  d4,.loop
            bra.w   .save_exit

; ------------------------------------------------------------------
; bapi == -1: q1 (5-bit code -> 3 values, with 3x burst emit!)
; ------------------------------------------------------------------
.case_m1:
            move.l  12(a5),d1           ; q1_ptr
            bge.w   .m1_cached
            ; Inline bs_get(5)
            moveq   #5,d2
            cmp.l   d7,d2
            bge.s   .m1_refill
            moveq   #32,d1
            sub.l   d7,d1
            move.l  d6,d0
            lsl.l   d1,d0
            moveq   #27,d1
            lsr.l   d1,d0
            subq.l  #5,d7
            bra.s   .m1_have
.m1_refill:
            moveq   #0,d0
            tst.l   d7
            beq.s   .m1_nr
            sub.l   d7,d2
            moveq   #32,d1
            sub.l   d7,d1
            move.l  d6,d0
            lsl.l   d1,d0
            lsr.l   d1,d0
.m1_nr:
            move.l  (a3)+,d6
            moveq   #32,d7
            tst.l   d2
            beq.s   .m1_have
            lsl.l   d2,d0
            moveq   #32,d1
            sub.l   d2,d1
            move.l  d6,d7
            lsr.l   d1,d7
            or.l    d7,d0
            move.l  d1,d7
.m1_have:
            add.w   d0,d0               ; code * 2
            ; Burst check: d4 >= 2 && bap[0] == -1 && bap[1] == -1?
            cmp.l   #2,d4
            blt.s   .m1_store_cache
            cmp.w   #$FFFF,(a2)         ; both next bap bytes == -1 (0xFF, 0xFF)?
            bne.s   .m1_store_cache

            ; Fast 3x burst emit (NO q1[0..1] or q1_ptr memory traffic!)
            addq.l  #2,a2               ; consume 2 extra bap bytes
            subq.l  #2,d4               ; consume 2 extra loop counts
            move.l  d0,d2               ; save code*2
            movea.l 0(a4),a6            ; q_1_0
            move.w  (a6,d2.w),d0
            ext.l   d0
            EMIT_ONE
            movea.l 4(a4),a6            ; q_1_1
            move.w  (a6,d2.w),d0
            ext.l   d0
            EMIT_ONE
            movea.l 8(a4),a6            ; q_1_2
            move.w  (a6,d2.w),d0
            ext.l   d0
            EMIT_ONE
            dbra.l  d4,.loop
            bra.w   .save_exit

.m1_store_cache:
            move.l  #1,12(a5)           ; q1_ptr = 1
            movea.l 8(a4),a6            ; q_1_2
            move.w  (a6,d0.w),0(a5)     ; q1[0]
            movea.l 4(a4),a6            ; q_1_1
            move.w  (a6,d0.w),2(a5)     ; q1[1]
            movea.l 0(a4),a6            ; q_1_0
            move.w  (a6,d0.w),d0
            ext.l   d0
            EMIT_ONE
            dbra.l  d4,.loop
            bra.w   .save_exit

.m1_cached:
            subq.l  #1,12(a5)           ; q1_ptr--
            add.w   d1,d1
            move.w  0(a5,d1.w),d0
            ext.l   d0
            EMIT_ONE
            dbra.l  d4,.loop
            bra.w   .save_exit

; ------------------------------------------------------------------
; bapi == -2: q2 (7-bit code -> 3 values, with 3x burst emit!)
; ------------------------------------------------------------------
.case_m2:
            move.l  16(a5),d1           ; q2_ptr
            bge.w   .m2_cached
            moveq   #7,d2
            cmp.l   d7,d2
            bge.s   .m2_refill
            moveq   #32,d1
            sub.l   d7,d1
            move.l  d6,d0
            lsl.l   d1,d0
            moveq   #25,d1
            lsr.l   d1,d0
            subq.l  #7,d7
            bra.s   .m2_have
.m2_refill:
            moveq   #0,d0
            tst.l   d7
            beq.s   .m2_nr
            sub.l   d7,d2
            moveq   #32,d1
            sub.l   d7,d1
            move.l  d6,d0
            lsl.l   d1,d0
            lsr.l   d1,d0
.m2_nr:
            move.l  (a3)+,d6
            moveq   #32,d7
            tst.l   d2
            beq.s   .m2_have
            lsl.l   d2,d0
            moveq   #32,d1
            sub.l   d2,d1
            move.l  d6,d7
            lsr.l   d1,d7
            or.l    d7,d0
            move.l  d1,d7
.m2_have:
            add.w   d0,d0               ; code * 2
            cmp.l   #2,d4
            blt.s   .m2_store_cache
            cmp.w   #$FEFE,(a2)         ; both next bap bytes == -2 (0xFE, 0xFE)?
            bne.s   .m2_store_cache

            addq.l  #2,a2
            subq.l  #2,d4
            move.l  d0,d2
            movea.l 12(a4),a6           ; q_2_0
            move.w  (a6,d2.w),d0
            ext.l   d0
            EMIT_ONE
            movea.l 16(a4),a6           ; q_2_1
            move.w  (a6,d2.w),d0
            ext.l   d0
            EMIT_ONE
            movea.l 20(a4),a6           ; q_2_2
            move.w  (a6,d2.w),d0
            ext.l   d0
            EMIT_ONE
            dbra.l  d4,.loop
            bra.w   .save_exit

.m2_store_cache:
            move.l  #1,16(a5)
            movea.l 20(a4),a6
            move.w  (a6,d0.w),4(a5)
            movea.l 16(a4),a6
            move.w  (a6,d0.w),6(a5)
            movea.l 12(a4),a6
            move.w  (a6,d0.w),d0
            ext.l   d0
            EMIT_ONE
            dbra.l  d4,.loop
            bra.w   .save_exit

.m2_cached:
            subq.l  #1,16(a5)
            add.w   d1,d1
            move.w  4(a5,d1.w),d0
            ext.l   d0
            EMIT_ONE
            dbra.l  d4,.loop
            bra.w   .save_exit

; ------------------------------------------------------------------
; bapi == 3: q_3[bs_get(3)]
; ------------------------------------------------------------------
.case_3:
            moveq   #3,d2
            cmp.l   d7,d2
            bge.s   .c3_refill
            moveq   #32,d1
            sub.l   d7,d1
            move.l  d6,d0
            lsl.l   d1,d0
            moveq   #29,d1
            lsr.l   d1,d0
            subq.l  #3,d7
            bra.s   .c3_have
.c3_refill:
            moveq   #0,d0
            tst.l   d7
            beq.s   .c3_nr
            sub.l   d7,d2
            moveq   #32,d1
            sub.l   d7,d1
            move.l  d6,d0
            lsl.l   d1,d0
            lsr.l   d1,d0
.c3_nr:
            move.l  (a3)+,d6
            moveq   #32,d7
            tst.l   d2
            beq.s   .c3_have
            lsl.l   d2,d0
            moveq   #32,d1
            sub.l   d2,d1
            move.l  d6,d7
            lsr.l   d1,d7
            or.l    d7,d0
            move.l  d1,d7
.c3_have:
            add.w   d0,d0
            movea.l 24(a4),a6
            move.w  (a6,d0.w),d0
            ext.l   d0
            bra.w   .emit_coeff

; ------------------------------------------------------------------
; bapi == -3: q4 (7-bit code -> 2 values, with 2x burst emit!)
; ------------------------------------------------------------------
.case_m3:
            tst.l   20(a5)              ; q4_ptr == 0?
            bne.s   .m3_read
            move.l  #-1,20(a5)
            move.w  8(a5),d0
            ext.l   d0
            EMIT_ONE
            dbra.l  d4,.loop
            bra.w   .save_exit
.m3_read:
            moveq   #7,d2
            cmp.l   d7,d2
            bge.s   .m3_refill
            moveq   #32,d1
            sub.l   d7,d1
            move.l  d6,d0
            lsl.l   d1,d0
            moveq   #25,d1
            lsr.l   d1,d0
            subq.l  #7,d7
            bra.s   .m3_have
.m3_refill:
            moveq   #0,d0
            tst.l   d7
            beq.s   .m3_nr
            sub.l   d7,d2
            moveq   #32,d1
            sub.l   d7,d1
            move.l  d6,d0
            lsl.l   d1,d0
            lsr.l   d1,d0
.m3_nr:
            move.l  (a3)+,d6
            moveq   #32,d7
            tst.l   d2
            beq.s   .m3_have
            lsl.l   d2,d0
            moveq   #32,d1
            sub.l   d2,d1
            move.l  d6,d7
            lsr.l   d1,d7
            or.l    d7,d0
            move.l  d1,d7
.m3_have:
            add.w   d0,d0
            tst.l   d4
            beq.s   .m3_store_cache
            cmp.b   #-3,(a2)            ; next bap byte == -3?
            bne.s   .m3_store_cache

            addq.l  #1,a2
            subq.l  #1,d4
            move.l  d0,d2
            movea.l 28(a4),a6           ; q_4_0
            move.w  (a6,d2.w),d0
            ext.l   d0
            EMIT_ONE
            movea.l 32(a4),a6           ; q_4_1
            move.w  (a6,d2.w),d0
            ext.l   d0
            EMIT_ONE
            dbra.l  d4,.loop
            bra.w   .save_exit

.m3_store_cache:
            clr.l   20(a5)
            movea.l 32(a4),a6
            move.w  (a6,d0.w),8(a5)
            movea.l 28(a4),a6
            move.w  (a6,d0.w),d0
            ext.l   d0
            bra.s   .emit_coeff

; ------------------------------------------------------------------
; bapi == 4: q_5[bs_get(4)]
; ------------------------------------------------------------------
.case_4:
            moveq   #4,d2
            cmp.l   d7,d2
            bge.s   .c4_refill
            moveq   #32,d1
            sub.l   d7,d1
            move.l  d6,d0
            lsl.l   d1,d0
            moveq   #28,d1
            lsr.l   d1,d0
            subq.l  #4,d7
            bra.s   .c4_have
.c4_refill:
            moveq   #0,d0
            tst.l   d7
            beq.s   .c4_nr
            sub.l   d7,d2
            moveq   #32,d1
            sub.l   d7,d1
            move.l  d6,d0
            lsl.l   d1,d0
            lsr.l   d1,d0
.c4_nr:
            move.l  (a3)+,d6
            moveq   #32,d7
            tst.l   d2
            beq.s   .c4_have
            lsl.l   d2,d0
            moveq   #32,d1
            sub.l   d2,d1
            move.l  d6,d7
            lsr.l   d1,d7
            or.l    d7,d0
            move.l  d1,d7
.c4_have:
            add.w   d0,d0
            movea.l 36(a4),a6
            move.w  (a6,d0.w),d0
            ext.l   d0
            bra.s   .emit_coeff

; ------------------------------------------------------------------
; default: signed bs_get_2(bapi) << (16 - bapi)
; ------------------------------------------------------------------
.case_default:
            ext.w   d0
            ext.l   d0
            move.l  d0,-(sp)
            move.l  d0,d2
            cmp.l   d7,d2
            bge.s   .cd_refill
            moveq   #32,d1
            sub.l   d7,d1
            move.l  d6,d0
            lsl.l   d1,d0
            moveq   #32,d1
            sub.l   d2,d1
            asr.l   d1,d0
            sub.l   d2,d7
            bra.s   .cd_have
.cd_refill:
            moveq   #0,d0
            tst.l   d7
            beq.s   .cd_nr
            sub.l   d7,d2
            moveq   #32,d1
            sub.l   d7,d1
            move.l  d6,d0
            lsl.l   d1,d0
            asr.l   d1,d0
.cd_nr:
            move.l  (a3)+,d6
            moveq   #32,d7
            tst.l   d2
            beq.s   .cd_have
            lsl.l   d2,d0
            moveq   #32,d1
            sub.l   d2,d1
            move.l  d6,d7
            lsr.l   d1,d7
            or.l    d7,d0
            move.l  d1,d7
.cd_have:
            moveq   #16,d1
            sub.l   (sp)+,d1
            lsl.l   d1,d0
            ext.l   d0

.emit_coeff:
            EMIT_ONE
            dbra.l  d4,.loop

.save_exit:
            move.l  a3,24(a5)
            move.l  d6,28(a5)
            move.l  d7,32(a5)
.done:
            movem.l (sp)+,d2-d7/a2-a6
            rts


; ==================================================================
; void ac3_coeff_get_coupling_asm(
;     int32_t         *samples,  ; 64(sp)
;     const uint8_t   *exp,      ; 68(sp)
;     const int8_t    *bap,      ; 72(sp)
;     ac3_cpl_ctx_t   *ctx,      ; 76(sp) -> a5
;     const ac3_qtab_t *qtab     ; 80(sp) -> a4
; );
; ==================================================================
_ac3_coeff_get_coupling_asm:
            movem.l d2-d7/a2-a6,-(sp)
            lea     -16(sp),sp
            movea.l 76(sp),a5
            movea.l 80(sp),a4

            movea.l 24(a5),a3
            move.l  28(a5),d6
            move.l  32(a5),d7

            move.l  36(a5),0(sp)
            clr.l   8(sp)
            move.l  44(a5),12(sp)

.cpl_outer:
            move.l  0(sp),d0
            cmp.l   40(a5),d0
            bge.w   .cpl_save_exit

            move.l  d0,d1
            add.l   #12,d1
            move.l  12(sp),d2
.cpl_bnd_skip:
            btst    #0,d2
            beq.s   .cpl_bnd_done
            lsr.l   #1,d2
            add.l   #12,d1
            bra.s   .cpl_bnd_skip
.cpl_bnd_done:
            lsr.l   #1,d2
            move.l  d2,12(sp)
            move.l  d1,4(sp)

            move.l  8(sp),d4
            lsl.l   #2,d4
            addq.l  #1,8(sp)
            movea.l 84(a5),a0
            adda.l  d4,a0
            movea.l 88(a5),a1
            lea     64(a5),a2
            move.l  52(a5),d4
            subq.l  #1,d4
            blt.s   .cpl_inner
.cpl_co_loop:
            move.l  (a0),d0
            lea     72(a0),a0
            move.l  (a1)+,d1
            muls.l  d1,d2:d0
            lsl.l   #6,d2
            rol.l   #6,d0
            and.l   #63,d0
            or.l    d0,d2
            move.l  d2,(a2)+
            dbra.l  d4,.cpl_co_loop

.cpl_inner:
            move.l  0(sp),d5
            cmp.l   4(sp),d5
            bge.w   .cpl_outer

            movea.l 72(sp),a2
            move.b  0(a2,d5.l),d0
            beq.s   .cpl_case_0
            cmp.b   #-1,d0
            beq.w   .cpl_case_m1
            cmp.b   #-2,d0
            beq.w   .cpl_case_m2
            cmp.b   #3,d0
            beq.w   .cpl_case_3
            cmp.b   #-3,d0
            beq.w   .cpl_case_m3
            cmp.b   #4,d0
            beq.w   .cpl_case_4
            bra.w   .cpl_case_def

.cpl_case_0:
            movea.l 64(sp),a0
            move.l  d5,d4
            lsl.l   #2,d4
            adda.l  d4,a0
            movea.l 68(sp),a1
            moveq   #0,d4
            move.b  0(a1,d5.l),d4
            subq.l  #5,d4
            moveq   #0,d3
.cpl_c0_ch:
            cmp.l   52(a5),d3
            bge.s   .cpl_c0_done
            move.l  48(a5),d0
            btst    d3,d0
            beq.s   .cpl_c0_next
            tst.b   56(a5,d3.w)
            bne.s   .cpl_c0_dith
            clr.l   (a0)
            bra.s   .cpl_c0_next
.cpl_c0_dith:
            moveq   #0,d0
            move.w  10(a5),d0
            move.w  d0,d1
            lsr.w   #8,d0
            lsl.w   #8,d1
            movea.l 40(a4),a6
            add.w   d0,d0
            move.w  (a6,d0.w),d0
            eor.w   d1,d0
            move.w  d0,10(a5)
            ext.l   d0
            move.l  d0,d1
            add.l   d0,d0
            add.l   d1,d0
            asr.l   #2,d0
            move.l  d3,d2
            lsl.l   #2,d2
            move.l  64(a5,d2.w),d2
            muls.l  d2,d1:d0
            swap    d1
            swap    d0
            move.w  d0,d1
            tst.l   d4
            bge.s   .cpl_c0_shr
            move.l  d4,d0
            neg.l   d0
            lsl.l   d0,d1
            move.l  d1,(a0)
            bra.s   .cpl_c0_next
.cpl_c0_shr:
            asr.l   d4,d1
            move.l  d1,(a0)
.cpl_c0_next:
            lea     1024(a0),a0
            addq.l  #1,d3
            bra.s   .cpl_c0_ch
.cpl_c0_done:
            addq.l  #1,0(sp)
            bra.w   .cpl_inner

.cpl_case_m1:
            move.l  12(a5),d1
            bge.s   .cm1_cached
            moveq   #5,d2
            cmp.l   d7,d2
            bge.s   .cm1_refill
            moveq   #32,d1
            sub.l   d7,d1
            move.l  d6,d0
            lsl.l   d1,d0
            moveq   #27,d1
            lsr.l   d1,d0
            subq.l  #5,d7
            bra.s   .cm1_have
.cm1_refill:
            moveq   #0,d0
            tst.l   d7
            beq.s   .cm1_nr
            sub.l   d7,d2
            moveq   #32,d1
            sub.l   d7,d1
            move.l  d6,d0
            lsl.l   d1,d0
            lsr.l   d1,d0
.cm1_nr:
            move.l  (a3)+,d6
            moveq   #32,d7
            tst.l   d2
            beq.s   .cm1_have
            lsl.l   d2,d0
            moveq   #32,d1
            sub.l   d2,d1
            move.l  d6,d7
            lsr.l   d1,d7
            or.l    d7,d0
            move.l  d1,d7
.cm1_have:
            add.w   d0,d0
            move.l  #1,12(a5)
            movea.l 8(a4),a6
            move.w  (a6,d0.w),0(a5)
            movea.l 4(a4),a6
            move.w  (a6,d0.w),2(a5)
            movea.l 0(a4),a6
            move.w  (a6,d0.w),d0
            ext.l   d0
            bra.w   .cpl_emit
.cm1_cached:
            subq.l  #1,12(a5)
            add.w   d1,d1
            move.w  0(a5,d1.w),d0
            ext.l   d0
            bra.w   .cpl_emit

.cpl_case_m2:
            move.l  16(a5),d1
            bge.s   .cm2_cached
            moveq   #7,d2
            cmp.l   d7,d2
            bge.s   .cm2_refill
            moveq   #32,d1
            sub.l   d7,d1
            move.l  d6,d0
            lsl.l   d1,d0
            moveq   #25,d1
            lsr.l   d1,d0
            subq.l  #7,d7
            bra.s   .cm2_have
.cm2_refill:
            moveq   #0,d0
            tst.l   d7
            beq.s   .cm2_nr
            sub.l   d7,d2
            moveq   #32,d1
            sub.l   d7,d1
            move.l  d6,d0
            lsl.l   d1,d0
            lsr.l   d1,d0
.cm2_nr:
            move.l  (a3)+,d6
            moveq   #32,d7
            tst.l   d2
            beq.s   .cm2_have
            lsl.l   d2,d0
            moveq   #32,d1
            sub.l   d2,d1
            move.l  d6,d7
            lsr.l   d1,d7
            or.l    d7,d0
            move.l  d1,d7
.cm2_have:
            add.w   d0,d0
            move.l  #1,16(a5)
            movea.l 20(a4),a6
            move.w  (a6,d0.w),4(a5)
            movea.l 16(a4),a6
            move.w  (a6,d0.w),6(a5)
            movea.l 12(a4),a6
            move.w  (a6,d0.w),d0
            ext.l   d0
            bra.w   .cpl_emit
.cm2_cached:
            subq.l  #1,16(a5)
            add.w   d1,d1
            move.w  4(a5,d1.w),d0
            ext.l   d0
            bra.w   .cpl_emit

.cpl_case_3:
            moveq   #3,d2
            cmp.l   d7,d2
            bge.s   .cc3_refill
            moveq   #32,d1
            sub.l   d7,d1
            move.l  d6,d0
            lsl.l   d1,d0
            moveq   #29,d1
            lsr.l   d1,d0
            subq.l  #3,d7
            bra.s   .cc3_have
.cc3_refill:
            moveq   #0,d0
            tst.l   d7
            beq.s   .cc3_nr
            sub.l   d7,d2
            moveq   #32,d1
            sub.l   d7,d1
            move.l  d6,d0
            lsl.l   d1,d0
            lsr.l   d1,d0
.cc3_nr:
            move.l  (a3)+,d6
            moveq   #32,d7
            tst.l   d2
            beq.s   .cc3_have
            lsl.l   d2,d0
            moveq   #32,d1
            sub.l   d2,d1
            move.l  d6,d7
            lsr.l   d1,d7
            or.l    d7,d0
            move.l  d1,d7
.cc3_have:
            add.w   d0,d0
            movea.l 24(a4),a6
            move.w  (a6,d0.w),d0
            ext.l   d0
            bra.w   .cpl_emit

.cpl_case_m3:
            tst.l   20(a5)
            bne.s   .cm3_read
            move.l  #-1,20(a5)
            move.w  8(a5),d0
            ext.l   d0
            bra.w   .cpl_emit
.cm3_read:
            moveq   #7,d2
            cmp.l   d7,d2
            bge.s   .cm3_refill
            moveq   #32,d1
            sub.l   d7,d1
            move.l  d6,d0
            lsl.l   d1,d0
            moveq   #25,d1
            lsr.l   d1,d0
            subq.l  #7,d7
            bra.s   .cm3_have
.cm3_refill:
            moveq   #0,d0
            tst.l   d7
            beq.s   .cm3_nr
            sub.l   d7,d2
            moveq   #32,d1
            sub.l   d7,d1
            move.l  d6,d0
            lsl.l   d1,d0
            lsr.l   d1,d0
.cm3_nr:
            move.l  (a3)+,d6
            moveq   #32,d7
            tst.l   d2
            beq.s   .cm3_have
            lsl.l   d2,d0
            moveq   #32,d1
            sub.l   d2,d1
            move.l  d6,d7
            lsr.l   d1,d7
            or.l    d7,d0
            move.l  d1,d7
.cm3_have:
            add.w   d0,d0
            clr.l   20(a5)
            movea.l 32(a4),a6
            move.w  (a6,d0.w),8(a5)
            movea.l 28(a4),a6
            move.w  (a6,d0.w),d0
            ext.l   d0
            bra.s   .cpl_emit

.cpl_case_4:
            moveq   #4,d2
            cmp.l   d7,d2
            bge.s   .cc4_refill
            moveq   #32,d1
            sub.l   d7,d1
            move.l  d6,d0
            lsl.l   d1,d0
            moveq   #28,d1
            lsr.l   d1,d0
            subq.l  #4,d7
            bra.s   .cc4_have
.cc4_refill:
            moveq   #0,d0
            tst.l   d7
            beq.s   .cc4_nr
            sub.l   d7,d2
            moveq   #32,d1
            sub.l   d7,d1
            move.l  d6,d0
            lsl.l   d1,d0
            lsr.l   d1,d0
.cc4_nr:
            move.l  (a3)+,d6
            moveq   #32,d7
            tst.l   d2
            beq.s   .cc4_have
            lsl.l   d2,d0
            moveq   #32,d1
            sub.l   d2,d1
            move.l  d6,d7
            lsr.l   d1,d7
            or.l    d7,d0
            move.l  d1,d7
.cc4_have:
            add.w   d0,d0
            movea.l 36(a4),a6
            move.w  (a6,d0.w),d0
            ext.l   d0
            bra.s   .cpl_emit

.cpl_case_def:
            ext.w   d0
            ext.l   d0
            move.l  d0,-(sp)
            move.l  d0,d2
            cmp.l   d7,d2
            bge.s   .ccd_refill
            moveq   #32,d1
            sub.l   d7,d1
            move.l  d6,d0
            lsl.l   d1,d0
            moveq   #32,d1
            sub.l   d2,d1
            asr.l   d1,d0
            sub.l   d2,d7
            bra.s   .ccd_have
.ccd_refill:
            moveq   #0,d0
            tst.l   d7
            beq.s   .ccd_nr
            sub.l   d7,d2
            moveq   #32,d1
            sub.l   d7,d1
            move.l  d6,d0
            lsl.l   d1,d0
            asr.l   d1,d0
.ccd_nr:
            move.l  (a3)+,d6
            moveq   #32,d7
            tst.l   d2
            beq.s   .ccd_have
            lsl.l   d2,d0
            moveq   #32,d1
            sub.l   d2,d1
            move.l  d6,d7
            lsr.l   d1,d7
            or.l    d7,d0
            move.l  d1,d7
.ccd_have:
            moveq   #16,d1
            sub.l   (sp)+,d1
            lsl.l   d1,d0
            ext.l   d0

.cpl_emit:
            move.l  d0,d5
            move.l  0(sp),d4
            movea.l 68(sp),a1
            moveq   #0,d0
            move.b  0(a1,d4.l),d0
            subq.l  #5,d0
            move.l  d0,-(sp)
            movea.l 64+4(sp),a0
            lsl.l   #2,d4
            adda.l  d4,a0
            moveq   #0,d3
.cpl_em_ch:
            cmp.l   52(a5),d3
            bge.s   .cpl_em_done
            move.l  48(a5),d0
            btst    d3,d0
            beq.s   .cpl_em_next
            move.l  d3,d2
            lsl.l   #2,d2
            move.l  64(a5,d2.w),d2
            move.l  d5,d0
            muls.l  d2,d1:d0
            swap    d1
            swap    d0
            move.w  d0,d1
            move.l  (sp),d0
            bge.s   .cpl_em_shr
            neg.l   d0
            lsl.l   d0,d1
            move.l  d1,(a0)
            bra.s   .cpl_em_next
.cpl_em_shr:
            asr.l   d0,d1
            move.l  d1,(a0)
.cpl_em_next:
            lea     1024(a0),a0
            addq.l  #1,d3
            bra.s   .cpl_em_ch
.cpl_em_done:
            addq.l  #4,sp
            addq.l  #1,0(sp)
            bra.w   .cpl_inner

.cpl_save_exit:
            move.l  a3,24(a5)
            move.l  d6,28(a5)
            move.l  d7,32(a5)
            lea     16(sp),sp
            movem.l (sp)+,d2-d7/a2-a6
            rts
