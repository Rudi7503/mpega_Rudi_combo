; ac3_ba_exp_asm.s
; Pure 68080 assembly implementations of:
;   1. ac3_parse_exponents_asm()  - register-resident bitstream, zero C calls
;   2. ac3_bit_allocate_band_asm() - main band-allocation loop (bands 20..end)
; vasmm68k_mot -Fhunk -m68080 -opt-speed

            section code,code

            xdef    _ac3_parse_exponents_asm
            xdef    _ac3_bit_allocate_band_asm

; ==================================================================
; int32_t ac3_parse_exponents_asm(
;     uint32_t **bs_ptr_io,   ; 48(sp)  (wait: pass ac3_exp_ctx_t *)
;     ...
; )
; Cleaner: single context pointer + params:
;   typedef struct { uint32_t *bs_ptr; uint32_t bs_word; uint32_t bs_left; } ac3_bs_t;
;   typedef struct { const int8_t *exp1, *exp2, *exp3; } ac3_exptab_t;
;
; int32_t ac3_parse_exponents_asm(
;     ac3_bs_t           *bs,       ; 48(sp) -> a5
;     int32_t             expstr,   ; 52(sp) -> d3 (1=D15, 2=D25, 3=D45)
;     int32_t             ngrps,    ; 56(sp) -> d4
;     uint32_t            exponent, ; 60(sp) -> d5
;     uint8_t            *dest,     ; 64(sp) -> a0
;     const ac3_exptab_t *etab      ; 68(sp) -> a4
; );
; Returns 0 on OK, 1 on exponent > 24.
; ==================================================================
_ac3_parse_exponents_asm:
            movem.l d2-d7/a2-a6,-(sp)
            ; 11 regs = 44B + 4B ret = 48(sp)
            movea.l 48(sp),a5           ; bs
            move.l  52(sp),d3           ; expstr
            move.l  56(sp),d4           ; ngrps
            move.l  60(sp),d5           ; exponent (uint8_t in low byte)
            movea.l 64(sp),a0           ; dest
            movea.l 68(sp),a4           ; etab

            movea.l 0(a5),a3            ; bs_ptr
            move.l  4(a5),d6            ; bs_word
            move.l  8(a5),d7            ; bs_left

            movea.l 0(a4),a1            ; exp1
            movea.l 4(a4),a2            ; exp2
            movea.l 8(a4),a6            ; exp3

            subq.l  #1,d4
            blt.w   .exp_ok

.exp_loop:
            ; Inline bs_get(7)
            moveq   #7,d2
            cmp.l   d7,d2
            bge.s   .ex_refill
            moveq   #32,d1
            sub.l   d7,d1
            move.l  d6,d0
            lsl.l   d1,d0
            moveq   #25,d1
            lsr.l   d1,d0
            subq.l  #7,d7
            bra.s   .ex_have
.ex_refill:
            moveq   #0,d0
            tst.l   d7
            beq.s   .ex_nr
            sub.l   d7,d2
            moveq   #32,d1
            sub.l   d7,d1
            move.l  d6,d0
            lsl.l   d1,d0
            lsr.l   d1,d0
.ex_nr:
            move.l  (a3)+,d6
            moveq   #32,d7
            tst.l   d2
            beq.s   .ex_have
            lsl.l   d2,d0
            moveq   #32,d1
            sub.l   d2,d1
            move.l  d6,d7
            lsr.l   d1,d7
            or.l    d7,d0
            move.l  d1,d7
.ex_have:
            ; d0 = exps (0..127)
            ; --- exp_1[exps] ---
            move.b  0(a1,d0.w),d1
            add.b   d1,d5
            cmp.b   #24,d5
            bhi.s   .exp_err
            cmp.l   #3,d3
            beq.s   .e1_d45
            cmp.l   #2,d3
            beq.s   .e1_d25
            move.b  d5,(a0)+
            bra.s   .e2
.e1_d45:
            move.b  d5,(a0)+
            move.b  d5,(a0)+
.e1_d25:
            move.b  d5,(a0)+
            move.b  d5,(a0)+

            ; --- exp_2[exps] ---
.e2:
            move.b  0(a2,d0.w),d1
            add.b   d1,d5
            cmp.b   #24,d5
            bhi.s   .exp_err
            cmp.l   #3,d3
            beq.s   .e2_d45
            cmp.l   #2,d3
            beq.s   .e2_d25
            move.b  d5,(a0)+
            bra.s   .e3
.e2_d45:
            move.b  d5,(a0)+
            move.b  d5,(a0)+
.e2_d25:
            move.b  d5,(a0)+
            move.b  d5,(a0)+

            ; --- exp_3[exps] ---
.e3:
            move.b  0(a6,d0.w),d1
            add.b   d1,d5
            cmp.b   #24,d5
            bhi.s   .exp_err
            cmp.l   #3,d3
            beq.s   .e3_d45
            cmp.l   #2,d3
            beq.s   .e3_d25
            move.b  d5,(a0)+
            dbra.l  d4,.exp_loop
            bra.s   .exp_ok
.e3_d45:
            move.b  d5,(a0)+
            move.b  d5,(a0)+
.e3_d25:
            move.b  d5,(a0)+
            move.b  d5,(a0)+
            dbra.l  d4,.exp_loop

.exp_ok:
            move.l  a3,0(a5)
            move.l  d6,4(a5)
            move.l  d7,8(a5)
            moveq   #0,d0
            movem.l (sp)+,d2-d7/a2-a6
            rts

.exp_err:
            move.l  a3,0(a5)
            move.l  d6,4(a5)
            move.l  d7,8(a5)
            moveq   #1,d0
            movem.l (sp)+,d2-d7/a2-a6
            rts


; ==================================================================
; void ac3_bit_allocate_band_asm(ac3_ba_ctx_t *ctx);
;
; typedef struct {
;   const uint8_t *exp;         ;  0
;   int8_t        *bap;         ;  4
;   const int32_t *hth;         ;  8
;   const int8_t  *deltba;      ; 12
;   const int8_t  *baptab156;   ; 16  (baptab + 156)
;   const int32_t *bndtab;      ; 20
;   const int8_t  *latab;       ; 24
;   int32_t        i;           ; 28
;   int32_t        j;           ; 32
;   int32_t        end;         ; 36
;   int32_t        fastleak;    ; 40
;   int32_t        slowleak;    ; 44
;   int32_t        fdecay;      ; 48
;   int32_t        sdecay;      ; 52
;   int32_t        fgain;       ; 56
;   int32_t        sgain;       ; 60
;   int32_t        dbknee;      ; 64
;   int32_t        floor;       ; 68
;   int32_t        snroffset;   ; 72
;   int32_t        halfrate;    ; 76
; } ac3_ba_ctx_t;
; ==================================================================
_ac3_bit_allocate_band_asm:
            movem.l d2-d7/a2-a6,-(sp)
            movea.l 48(sp),a6           ; ctx
            movea.l 0(a6),a0            ; exp
            movea.l 4(a6),a1            ; bap
            movea.l 16(a6),a2           ; baptab + 156
            movea.l 20(a6),a3           ; bndtab
            movea.l 24(a6),a4           ; latab

            move.l  28(a6),d5           ; i
            move.l  32(a6),d6           ; j
            move.l  40(a6),d7           ; fastleak
            ; slowleak kept in 44(a6)

.ba_outer:
            ; endband = (bndtab[i-20] < end) ? bndtab[i-20] : end
            move.l  d5,d0
            sub.l   #20,d0
            lsl.l   #2,d0
            move.l  0(a3,d0.l),d4       ; bndtab[i-20]
            cmp.l   36(a6),d4           ; vs end
            ble.s   .ba_eb_ok
            move.l  36(a6),d4
.ba_eb_ok:
            ; startband saved on stack
            move.l  d6,-(sp)            ; 0(sp) = startband

            ; psd = 128 * exp[j++]
            moveq   #0,d3
            move.b  0(a0,d6.l),d3
            lsl.l   #7,d3               ; psd
            addq.l  #1,d6               ; j++

.ba_psd_loop:
            cmp.l   d4,d6               ; j < endband?
            bge.s   .ba_psd_done
            moveq   #0,d0
            move.b  0(a0,d6.l),d0
            lsl.l   #7,d0               ; next = 128 * exp[j]
            addq.l  #1,d6
            move.l  d0,d1
            sub.l   d3,d1               ; delta = next - psd
            move.l  d1,d2
            asr.l   #8,d2
            asr.l   #1,d2               ; delta >> 9
            cmp.l   #-2,d2
            ble.s   .ba_psd_set
            cmp.l   #-1,d2
            beq.s   .ba_psd_m1
            tst.l   d2
            bne.s   .ba_psd_loop
            ; case 0: psd += latab[delta >> 1]
            asr.l   #1,d1
            move.b  0(a4,d1.l),d2
            ext.w   d2
            ext.l   d2
            add.l   d2,d3
            bra.s   .ba_psd_loop
.ba_psd_m1:
            ; case -1: psd = next + latab[(-delta) >> 1]
            neg.l   d1
            asr.l   #1,d1
            move.b  0(a4,d1.l),d2
            ext.w   d2
            ext.l   d2
            add.l   d2,d0
.ba_psd_set:
            move.l  d0,d3
            bra.s   .ba_psd_loop

.ba_psd_done:
            ; UPDATE_LEAK:
            ; fastleak += fdecay; if (fastleak > psd + fgain) fastleak = psd + fgain
            add.l   48(a6),d7
            move.l  d3,d0
            add.l   56(a6),d0           ; psd + fgain
            cmp.l   d0,d7
            ble.s   .ba_fl_ok
            move.l  d0,d7
.ba_fl_ok:
            ; slowleak += sdecay; if (slowleak > psd + sgain) slowleak = psd + sgain
            move.l  44(a6),d1
            add.l   52(a6),d1
            move.l  d3,d0
            add.l   60(a6),d0           ; psd + sgain
            cmp.l   d0,d1
            ble.s   .ba_sl_ok
            move.l  d0,d1
.ba_sl_ok:
            move.l  d1,44(a6)

            ; mask = (fastleak < slowleak) ? fastleak : slowleak
            move.l  d7,d0
            cmp.l   d1,d0
            ble.s   .ba_mk_ok
            move.l  d1,d0
.ba_mk_ok:
            ; COMPUTE_MASK:
            ; if (psd > dbknee) mask -= (psd - dbknee) >> 2
            move.l  d3,d1
            sub.l   64(a6),d1           ; psd - dbknee
            ble.s   .ba_dk_ok
            asr.l   #2,d1
            sub.l   d1,d0
.ba_dk_ok:
            ; if (mask > hth[i >> halfrate]) mask = hth[i >> halfrate]
            move.l  d5,d1
            move.l  76(a6),d2
            asr.l   d2,d1               ; i >> halfrate
            lsl.l   #2,d1
            movea.l 8(a6),a5            ; hth
            move.l  0(a5,d1.l),d1
            cmp.l   d1,d0
            ble.s   .ba_hth_ok
            move.l  d1,d0
.ba_hth_ok:
            ; mask -= snroffset + 128 * deltba[i]
            movea.l 12(a6),a5           ; deltba
            move.b  0(a5,d5.l),d1
            ext.w   d1
            ext.l   d1
            lsl.l   #7,d1               ; 128 * deltba[i]
            add.l   72(a6),d1           ; + snroffset
            sub.l   d1,d0
            ; mask = (mask > 0) ? 0 : ((-mask) >> 5)
            ble.s   .ba_neg
            moveq   #0,d0
            bra.s   .ba_flr
.ba_neg:
            neg.l   d0
            asr.l   #5,d0
.ba_flr:
            sub.l   68(a6),d0           ; mask -= floor
            addq.l  #1,d5               ; i++

            ; j = startband; do { bap[j] = baptab156[mask + 4*exp[j]]; } while (++j < endband);
            move.l  (sp)+,d6            ; startband
.ba_fill_loop:
            moveq   #0,d1
            move.b  0(a0,d6.l),d1       ; exp[j]
            lsl.l   #2,d1               ; 4 * exp[j]
            add.l   d0,d1               ; mask + 4 * exp[j]
            move.b  0(a2,d1.l),0(a1,d6.l)
            addq.l  #1,d6
            cmp.l   d4,d6
            blt.s   .ba_fill_loop

            cmp.l   36(a6),d6           ; j < end?
            blt.w   .ba_outer

            movem.l (sp)+,d2-d7/a2-a6
            rts
