; aac_pcm_asm.s
; Apollo 68080 ASM routines for FAAD2 output_to_PCM (16-bit stereo)
; vasmm68k_mot -Fhunk -m68080 -opt-speed

            section code,code

            xdef    _aac_output_16bit_stereo_asm
            xdef    _aac_quant_win_asm
            xdef    _aac_quant_long_asm
            xdef    _aac_tns_ar_filter_asm
            xdef    _aac_ms_band_asm
            xdef    _memcpy
            xdef    _memset

; void aac_output_16bit_stereo_asm(const int32_t *inL, const int32_t *inR,
;                                  int16_t *out, uint32_t frame_len);
_aac_output_16bit_stereo_asm:
            movem.l d2-d7/a2,-(sp)
            ; 7 regs = 28B + 4B ret = 32(sp)
            movea.l 32(sp),a0           ; inL
            movea.l 36(sp),a1           ; inR
            movea.l 40(sp),a2           ; out
            move.l  44(sp),d7           ; frame_len
            subq.l  #1,d7
            blt.s   .out_done

            moveq   #14,d2              ; REAL_BITS
            move.l  #32767,d3
            move.l  #8192,d4            ; 1 << (REAL_BITS - 1)
            move.l  #$1FFFC000,d5       ; REAL_CONST(32767)
            move.l  #$E0000000,d6       ; REAL_CONST(-32768)

.out_loop:
            move.l  (a0)+,d0
            bmi.s   .l_neg
            cmp.l   d5,d0
            bge.s   .l_hi
            add.l   d4,d0
            asr.l   d2,d0
            bra.s   .l_store
.l_hi:
            move.w  d3,d0
            bra.s   .l_store
.l_neg:
            cmp.l   d6,d0
            ble.s   .l_lo
            sub.l   d4,d0
            asr.l   d2,d0
            bra.s   .l_store
.l_lo:
            move.w  #-32768,d0
.l_store:
            move.w  d0,(a2)+

            move.l  (a1)+,d1
            bmi.s   .r_neg
            cmp.l   d5,d1
            bge.s   .r_hi
            add.l   d4,d1
            asr.l   d2,d1
            bra.s   .r_store
.r_hi:
            move.w  d3,d1
            bra.s   .r_store
.r_neg:
            cmp.l   d6,d1
            ble.s   .r_lo
            sub.l   d4,d1
            asr.l   d2,d1
            bra.s   .r_store
.r_lo:
            move.w  #-32768,d1
.r_store:
            move.w  d1,(a2)+

            dbra.l  d7,.out_loop
.out_done:
            movem.l (sp)+,d2-d7/a2
            rts

; uint8_t aac_quant_win_asm(const int16_t *q_ptr, real_t *spec_ptr,
;                           uint32_t width, const real_t *iq_table,
;                           int32_t exp, real_t pow2_frac,
;                           int32_t sat_shift_mask);
_aac_quant_win_asm:
            movem.l d2-d7/a2-a4,-(sp)
            ; 9 regs = 36B + 4B ret = 40(sp)
            movea.l 40(sp),a0           ; q_ptr
            movea.l 44(sp),a1           ; spec_ptr
            move.l  48(sp),d7           ; width
            movea.l 52(sp),a2           ; iq_table
            move.l  56(sp),d4           ; exp
            move.l  60(sp),a3           ; pow2_frac (0 if frac==0)
            move.l  64(sp),d5           ; sat_shift_mask
            moveq   #0,d3               ; error = 0

            subq.l  #1,d7
            blt.w   .qw_done

            cmpi.l  #-32,d4
            bne.s   .qw_check_exp
.qw_zero_loop:
            clr.l   (a1)+
            dbra.l  d7,.qw_zero_loop
            bra.w   .qw_done

.qw_check_exp:
            tst.l   d4
            ble.s   .qw_rshift_init
            move.l  d4,d6
            addq.l  #1,d6               ; d6 = exp + 1
            bra.s   .qw_loop

.qw_rshift_init:
            neg.l   d4                  ; d4 = -exp (>= 0)
            moveq   #-1,d6              ; flag: right shift mode

.qw_loop:
            cmpi.l  #1,d7
            blt.s   .qw_single
            tst.l   (a0)
            bne.s   .qw_single
            addq.l  #4,a0
            clr.l   (a1)+
            clr.l   (a1)+
            subq.l  #2,d7
            bge.s   .qw_loop
            bra.w   .qw_done
.qw_single:
            move.w  (a0)+,d0
            bne.s   .qw_nonzero
            clr.l   (a1)+
            dbra.l  d7,.qw_loop
            bra.w   .qw_done

.qw_nonzero:
            ext.l   d0                  ; int aq = q
            moveq   #0,d2               ; sign flag (0=pos, 1=neg)
            tst.l   d0
            bpl.s   .qw_pos
            neg.l   d0
            moveq   #1,d2
.qw_pos:
            cmpi.l  #1026,d0
            bge.s   .qw_interp
            lsl.l   #2,d0
            move.l  (a2,d0.l),d0        ; iq_table[aq]
            tst.l   d2
            beq.s   .qw_scale
            neg.l   d0
            bra.s   .qw_scale

.qw_interp:
            cmpi.l  #8192,d0
            blt.s   .qw_do_interp
            moveq   #17,d3              ; error = 17
            moveq   #0,d0
            bra.s   .qw_store

.qw_do_interp:
            move.l  d0,d1
            andi.l  #7,d1
            lsl.l   #8,d1
            lsl.l   #3,d1               ; errcorr[aq&7] = (aq&7) << 11
            lsr.l   #3,d0
            lsl.l   #2,d0
            lea     (a2,d0.l),a4
            move.l  (a4)+,d0            ; x1
            move.l  (a4),d2             ; x2 (Wait: clobbered d2! Save sign on stack or reload!)
            sub.l   d0,d2               ; x2 - x1
            muls.l  d2,d2:d1            ; MUL_R(errcorr, x2-x1): d2=hi, d1=lo
            move.l  #14,-(sp)
            move.l  d0,-(sp)            ; save x1
            moveq   #14,d0
            lsr.l   d0,d1
            moveq   #18,d0
            lsl.l   d0,d2
            or.l    d2,d1               ; MUL_R result
            move.l  (sp)+,d0            ; x1
            addq.l  #4,sp
            add.l   d1,d0
            asl.l   #4,d0               ; * 16
            tst.w   -2(a0)              ; check original q sign
            bpl.s   .qw_scale
            neg.l   d0

.qw_scale:
            tst.l   d6
            bmi.s   .qw_rshift
            ; SAT_SHIFT(d0, exp=d4, sat_shift_mask=d5, exp+1=d6)
            move.l  d0,d1
            asr.l   d6,d1
            eor.l   d0,d1
            and.l   d5,d1
            bne.s   .qw_sat
            lsl.l   d4,d0
            bra.s   .qw_frac
.qw_sat:
            tst.l   d0
            bmi.s   .qw_sat_neg
            move.l  #$7FFFFFFF,d0
            bra.s   .qw_frac
.qw_sat_neg:
            move.l  #$80000000,d0
            bra.s   .qw_frac

.qw_rshift:
            asr.l   d4,d0

.qw_frac:
            move.l  a3,d1               ; pow2_frac
            beq.s   .qw_store
            ; MUL_C(d0, d1): shift 28
            muls.l  d1,d1:d0
            moveq   #28,d2
            lsr.l   d2,d0
            lsl.l   #4,d1
            or.l    d1,d0

.qw_store:
            move.l  d0,(a1)+
            dbra.l  d7,.qw_loop

.qw_done:
            move.l  d3,d0
            movem.l (sp)+,d2-d7/a2-a4
            rts

; uint8_t aac_quant_long_asm(uint32_t num_swb, const uint16_t *swb_offset,
;                            const int16_t *scale_factors, const uint8_t *sfb_cb,
;                            const int16_t *q_data, int32_t *spec_data,
;                            const int32_t *iq_table, const int32_t *pow2_table,
;                            int32_t bias);
_aac_quant_long_asm:
            movem.l d2-d7/a2-a6,-(sp)
            ; 11 regs = 44B + 4B ret = 48(sp)
            ; 48=num_swb, 52=swb_offset, 56=scale_factors, 60=sfb_cb
            ; 64=q_data, 68=spec_data, 72=iq_table, 76=pow2_table, 80=bias
            move.l  48(sp),d0           ; num_swb
            subq.l  #1,d0
            blt.w   .ql_ok_ret
            move.l  d0,-(sp)            ; 0(sp) = sfb_rem (args now +4: 56=swb, 60=sf, 64=cb, 68=q, 72=spec, 76=iq, 80=pow2, 84=bias)
            clr.l   -(sp)               ; 0(sp) = error_acc, 4(sp) = sfb_rem (args now +8: 60=swb, 64=sf, 68=cb, 72=q, 76=spec, 80=iq, 84=pow2, 88=bias)

            movea.l 60(sp),a5           ; swb_offset
            movea.l 64(sp),a6           ; scale_factors
            movea.l 68(sp),a4           ; sfb_cb (use stack or increment!)
            movea.l 72(sp),a0           ; q_ptr
            movea.l 76(sp),a1           ; spec_ptr
            movea.l 80(sp),a2           ; iq_table

.ql_sfb_loop:
            moveq   #0,d7
            move.w  2(a5),d7
            moveq   #0,d0
            move.w  (a5)+,d0
            sub.l   d0,d7               ; width = swb_offset[sfb+1] - swb_offset[sfb]
            move.l  d7,d0
            addq.l  #3,d0
            cmpi.l  #1024,d0
            blt.s   .ql_w_ok
            move.l  #17,0(sp)           ; error = 17
            addq.l  #2,a6
            addq.l  #1,a4
            bra.w   .ql_next_sfb

.ql_w_ok:
            move.w  (a6)+,d4            ; scale_factor
            ext.l   d4
            sub.l   88(sp),d4           ; - bias
            cmpi.l  #120,d4
            ble.s   .ql_sf_cap
            moveq   #120,d4
.ql_sf_cap:
            move.b  (a4)+,d0            ; cb
            cmpi.b  #13,d0
            blt.s   .ql_sf_ready
            cmpi.b  #15,d0
            bgt.s   .ql_sf_ready
            moveq   #0,d4               ; IS / PNS -> sf = 0
.ql_sf_ready:
            move.l  d4,d0
            andi.l  #3,d0               ; frac
            beq.s   .ql_no_frac
            lsl.l   #2,d0
            movea.l 84(sp),a3           ; pow2_table
            movea.l (a3,d0.l),a3        ; pow2_frac
            bra.s   .ql_frac_ok
.ql_no_frac:
            suba.l  a3,a3               ; pow2_frac = 0
.ql_frac_ok:
            asr.l   #2,d4               ; exp = sf >> 2
            moveq   #0,d5               ; sat_shift_mask = 0
            tst.l   d4
            ble.s   .ql_call_win
            moveq   #31,d0
            sub.l   d4,d0               ; 31 - exp
            moveq   #-1,d5
            lsl.l   d0,d5               ; (~0u << (31 - exp))
.ql_call_win:
            ; Call _aac_quant_win_asm(a0=q_ptr, a1=spec_ptr, d7=width, a2=iq, d4=exp, a3=pow2_frac, d5=mask)
            movem.l d7/a0-a1/a4-a6,-(sp) ; 6 regs = 24B
            move.l  d5,-(sp)
            move.l  a3,-(sp)
            move.l  d4,-(sp)
            move.l  a2,-(sp)
            move.l  d7,-(sp)
            move.l  a1,-(sp)
            move.l  a0,-(sp)
            bsr.w   _aac_quant_win_asm
            lea     28(sp),sp
            tst.l   d0
            beq.s   .ql_no_err
            move.l  d0,24(sp)           ; error_acc (6 regs = 24B)
.ql_no_err:
            movem.l (sp)+,d7/a0-a1/a4-a6
            move.l  d7,d0
            add.l   d0,d0
            adda.l  d0,a0               ; q_ptr += width * 2
            add.l   d0,d0
            adda.l  d0,a1               ; spec_ptr += width * 4

.ql_next_sfb:
            subq.l  #1,4(sp)
            bge.w   .ql_sfb_loop

            move.l  (sp)+,d0            ; pop error_acc
            addq.l  #4,sp               ; pop sfb_rem
            movem.l (sp)+,d2-d7/a2-a6
            rts

.ql_ok_ret:
            moveq   #0,d0
            movem.l (sp)+,d2-d7/a2-a6
            rts

; void aac_tns_ar_filter_asm(int32_t *spectrum, uint32_t size, int32_t inc,
;                            const int32_t *lpc, uint32_t order, uint32_t exp);
_aac_tns_ar_filter_asm:
            movem.l d2-d7/a2-a6,-(sp)
            ; 11 regs = 44B + 4B ret = 48(sp)
            move.l  68(sp),d0           ; exp
            cmpi.l  #4,d0
            bge.w   .tns_ret
            move.l  52(sp),d7           ; size
            subq.l  #1,d7
            blt.w   .tns_ret
            move.l  64(sp),d6           ; order
            subq.l  #1,d6
            blt.w   .tns_ret

            suba.w  #160,sp             ; state[40]
            ; args now at 48 + 160 = 208(sp)
            movea.l sp,a1
            moveq   #39,d1
.tns_clr:
            clr.l   (a1)+
            dbra    d1,.tns_clr

            movea.l 208(sp),a0          ; spectrum
            move.l  216(sp),d5          ; inc
            lsl.l   #2,d5               ; inc_bytes = inc * 4
            movea.l 220(sp),a2          ; lpc
            addq.l  #4,a2               ; &lpc[1]
            move.l  224(sp),d4          ; order
            lsl.l   #2,d4               ; order_bytes = order * 4
            movea.l 228(sp),a1          ; exp (0..3)
            movea.l sp,a3               ; &state[0]

.tns_i_loop:
            moveq   #0,d0               ; y = 0
            movea.l a3,a4               ; &state[state_index]
            movea.l a2,a5               ; &lpc[1]
            move.l  d6,d2               ; j = order - 1
.tns_j_loop:
            move.l  (a4)+,d1
            muls.l  (a5)+,d3:d1
            movea.l d2,a6               ; save j
            moveq   #28,d2
            lsr.l   d2,d1
            lsl.l   #4,d3
            or.l    d3,d1
            add.l   d1,d0
            move.l  a6,d2               ; restore j
            dbra    d2,.tns_j_loop

            move.l  a1,d1               ; exp
            lsl.l   d1,d0               ; y * mul
            move.l  (a0),d1
            sub.l   d0,d1               ; y_new = *spectrum - (y * mul)

            subq.l  #4,a3
            cmpa.l  sp,a3
            bge.s   .tns_idx_ok
            lea     (sp,d4.l),a3
            subq.l  #4,a3
.tns_idx_ok:
            move.l  d1,(a3)             ; state[state_index] = y_new
            move.l  d1,(a3,d4.l)        ; state[state_index + order] = y_new
            move.l  d1,(a0)             ; *spectrum = y_new
            adda.l  d5,a0               ; spectrum += inc_bytes
            dbra.l  d7,.tns_i_loop

            adda.w  #160,sp
.tns_ret:
            movem.l (sp)+,d2-d7/a2-a6
            rts

; void aac_ms_band_asm(int32_t *l, int32_t *r, uint32_t count);
_aac_ms_band_asm:
            movem.l d2-d3,-(sp)
            movea.l 12(sp),a0           ; l
            movea.l 16(sp),a1           ; r
            move.l  20(sp),d2           ; count
            subq.l  #1,d2
            blt.s   .ms_done
.ms_loop:
            move.l  (a0),d0
            move.l  (a1),d1
            move.l  d0,d3
            add.l   d1,d0
            move.l  d0,(a0)+
            sub.l   d1,d3
            move.l  d3,(a1)+
            dbra.l  d2,.ms_loop
.ms_done:
            movem.l (sp)+,d2-d3
            rts

; void *memcpy(void *dst, const void *src, size_t n);
_memcpy:
            movea.l 4(sp),a0            ; dst
            movea.l 8(sp),a1            ; src
            move.l  12(sp),d0           ; n
            move.l  a0,-(sp)            ; save return value
            move.l  d0,d1
            lsr.l   #4,d1               ; n / 16
            subq.l  #1,d1
            blt.s   .mc_tail
.mc_16:
            load    (a1)+,e0
            load    (a1)+,e1
            store   e0,(a0)+
            store   e1,(a0)+
            dbra.l  d1,.mc_16
.mc_tail:
            andi.l  #15,d0
            subq.l  #1,d0
            blt.s   .mc_done
.mc_1:
            move.b  (a1)+,(a0)+
            dbra    d0,.mc_1
.mc_done:
            move.l  (sp)+,d0
            rts

; void *memset(void *dst, int c, size_t n);
_memset:
            movea.l 4(sp),a0            ; dst
            move.l  8(sp),d1            ; c
            move.l  12(sp),d0           ; n
            move.l  a0,-(sp)            ; save return value
            move.l  d2,-(sp)
            andi.l  #$FF,d1
            beq.s   .ms0_64
            move.l  d1,d2
            lsl.w   #8,d1
            or.w    d2,d1
            move.w  d1,d2
            swap    d1
            move.w  d2,d1
            move.l  d1,-(sp)
            move.l  d1,-(sp)
            load    (sp)+,e0
            bra.s   .ms_chk32
.ms0_64:
            peor    e0,e0,e0
.ms_chk32:
            move.l  d0,d2
            lsr.l   #5,d2               ; n / 32
            subq.l  #1,d2
            blt.s   .ms_tail
.ms_32:
            store   e0,(a0)+
            store   e0,(a0)+
            store   e0,(a0)+
            store   e0,(a0)+
            dbra.l  d2,.ms_32
.ms_tail:
            andi.l  #31,d0
            subq.l  #1,d0
            blt.s   .ms_end
.ms_1:
            move.b  d1,(a0)+
            dbra    d0,.ms_1
.ms_end:
            move.l  (sp)+,d2
            move.l  (sp)+,d0
            rts
            end
