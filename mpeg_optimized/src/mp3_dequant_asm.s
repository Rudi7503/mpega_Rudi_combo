; mp3_dequant_asm.s
; Apollo 68080 reine Integer-Dequantisierung fuer MP3 (0 FPU-Instruktionen!)
; vasmm68k_mot -Fhunk -m68080 -opt-speed
;
; Berechnung pro Scalefactor-Band (ohne 68881-FPU):
;   scale_q18 = 2^(qexp / 4) = pow2_rem_q14[qexp & 3] * 2^((qexp >> 2) - 14)
;   |v| == 1  -> +/- unit_q18 (ohne Multiplikation)
;   |v| >= 2  -> (pow43_q12[|v|] * pow2_rem_q14) >> (26 - (qexp >> 2))

            section code,code

            xdef    _mp3_dequant_band_q18_asm
            xdef    _mp3_dequant_long_all_asm
            xdef    _mp3_zero_lwords_asm
            xdef    _mp3_zero_ammx

; void mp3_zero_ammx(void *dst, int count_32b_blocks);
; Nullt 32-Byte-Bloecke (z.B. 72 x 32B = 2304B) mittels AMMX store e0,(a0)+
_mp3_zero_ammx:
            movea.l 4(sp),a0
            move.l  8(sp),d0
            ble.s   .za_done
            peor    e0,e0,e0
            lsr.l   #1,d0
            bcc.s   .za_even
            store   e0,(a0)+
            store   e0,(a0)+
            store   e0,(a0)+
            store   e0,(a0)+
.za_even:   subq.l  #1,d0
            blt.s   .za_done
.za_loop:   store   e0,(a0)+
            store   e0,(a0)+
            store   e0,(a0)+
            store   e0,(a0)+
            store   e0,(a0)+
            store   e0,(a0)+
            store   e0,(a0)+
            store   e0,(a0)+
            dbra.l  d0,.za_loop
.za_done:   rts

; void mp3_zero_lwords_asm(int32_t *dst, int count);
; Schnelles Nullen von 32-Bit-Worten (z.B. Restbereich xr_q18[nz_end..575])
_mp3_zero_lwords_asm:
            movea.l 4(sp),a0            ; dst
            move.l  8(sp),d0            ; count
            ble.s   .zl_done
            moveq   #0,d1
            subq.l  #1,d0
.zl_loop:   move.l  d1,(a0)+
            dbra.l  d0,.zl_loop
.zl_done:   rts

; void mp3_dequant_band_q18_asm(
;     const int32_t *is_ptr,   /* 48(sp) */
;     int32_t *xr_ptr,         /* 52(sp) */
;     int count,               /* 56(sp) */
;     int qexp,                /* 60(sp) */
;     const uint32_t *pow43    /* 64(sp) */
; );
_mp3_dequant_band_q18_asm:
            movem.l d2-d7/a2-a4,-(sp)
            ; 9 regs = 36 bytes + 4B ret = 40(sp)
            movea.l 40(sp),a0           ; a0 = is_ptr
            movea.l 44(sp),a1           ; a1 = xr_ptr
            move.l  48(sp),d3           ; d3 = count
            ble.w   .dq_done
            move.l  52(sp),d0           ; d0 = qexp
            movea.l 56(sp),a2           ; a2 = pow43_q12

            ; rem = qexp & 3 -> pow2_rem_q14[rem] in d4
            move.l  d0,d1
            andi.l  #3,d1
            lsl.l   #2,d1
            lea     pow2_rem_q14_tab(pc),a3
            move.l  (a3,d1.l),d4        ; d4 = pow2_rem_q14[rem]

            ; e = qexp >> 2 (arithmetisch)
            asr.l   #2,d0
            ; rshift = 26 - e
            moveq   #26,d7
            sub.l   d0,d7               ; d7 = rshift

            cmpi.l  #32,d7
            bge.w   .dq_all_zero
            tst.l   d7
            ble.w   .dq_lshift_path

            ; --- Normalpfad: 1 <= rshift <= 31 ---
            ; unit_q18 = (rshift >= 12) ? (d4 >> (rshift - 12)) : (d4 << (12 - rshift))
            move.l  d4,d5
            move.l  d7,d1
            subi.l  #12,d1
            blt.s   .dq_unit_shl
            lsr.l   d1,d5
            bra.s   .dq_unit_ok
.dq_unit_shl:
            neg.l   d1
            lsl.l   d1,d5
.dq_unit_ok:
            move.l  d5,d6
            neg.l   d6                  ; d6 = -unit_q18

            moveq   #32,d2
            sub.l   d7,d2               ; d2 = 32 - rshift (fuer 64-Bit-Shift)
            move.l  #8191,d1
            movea.l d1,a3               ; a3 = 8191 clamp
            subq.l  #1,d3               ; loop counter

.dq_loop:
            move.l  (a0)+,d0            ; v = *is_ptr++
            beq.s   .dq_zero
            cmpi.l  #1,d0
            beq.s   .dq_one
            cmpi.l  #-1,d0
            beq.s   .dq_neg1

            ; |v| >= 2
            move.l  d0,a4               ; save sign of v in a4
            bpl.s   .dq_abs_ok
            neg.l   d0
.dq_abs_ok:
            cmpi.l  #8191,d0            ; |v| > 8191?
            ble.s   .dq_lut
            move.l  #8191,d0
.dq_lut:
            lsl.l   #2,d0
            move.l  (a2,d0.l),d0        ; d0 = pow43_q12[|v|]
            mulu.l  d4,d1:d0            ; d1:d0 = pow43_q12 * pow2_rem_q14 (unsigned 64-bit)
            lsr.l   d7,d0               ; low >>= rshift
            lsl.l   d2,d1               ; high <<= (32 - rshift)
            or.l    d1,d0               ; d0 = (prod64 >> rshift)
            move.l  a4,d1
            bpl.s   .dq_store
            neg.l   d0
.dq_store:
            move.l  d0,(a1)+
            dbf     d3,.dq_loop
            bra.w   .dq_done

.dq_zero:
            clr.l   (a1)+
            dbf     d3,.dq_loop
            bra.w   .dq_done

.dq_one:
            move.l  d5,(a1)+
            dbf     d3,.dq_loop
            bra.w   .dq_done

.dq_neg1:
            move.l  d6,(a1)+
            dbf     d3,.dq_loop
            bra.w   .dq_done

            ; --- Extrem lauter Pfad: rshift <= 0 (lshift = -rshift) ---
.dq_lshift_path:
            neg.l   d7                  ; d7 = lshift (>= 0)
            move.l  d7,d0
            addi.l  #12,d0              ; unit shift = lshift + 12
            move.l  d4,d5
            lsl.l   d0,d5
            move.l  d5,d6
            neg.l   d6
            move.l  #8191,d1
            movea.l d1,a3
            subq.l  #1,d3
.dql_loop:
            move.l  (a0)+,d0
            beq.s   .dql_zero
            cmpi.l  #1,d0
            beq.s   .dql_one
            cmpi.l  #-1,d0
            beq.s   .dql_neg1
            move.l  d0,a4
            bpl.s   .dql_abs
            neg.l   d0
.dql_abs:   cmpi.l  #8191,d0
            ble.s   .dql_lut
            move.l  #8191,d0
.dql_lut:   lsl.l   #2,d0
            move.l  (a2,d0.l),d0
            mulu.l  d4,d1:d0
            lsl.l   d7,d0               ; fuer rshift <= 0 passt Ergebnis in 32-Bit
            move.l  a4,d1
            bpl.s   .dql_store
            neg.l   d0
.dql_store: move.l  d0,(a1)+
            dbf     d3,.dql_loop
            bra.s   .dq_done
.dql_zero:  clr.l   (a1)+
            dbf     d3,.dql_loop
            bra.s   .dq_done
.dql_one:   move.l  d5,(a1)+
            dbf     d3,.dql_loop
            bra.s   .dq_done
.dql_neg1:  move.l  d6,(a1)+
            dbf     d3,.dql_loop
            bra.s   .dq_done

            ; --- rshift >= 32: Alle Werte sind 0 ---
.dq_all_zero:
            moveq   #0,d0
            subq.l  #1,d3
.dqz_loop:  move.l  d0,(a1)+
            dbf     d3,.dqz_loop

.dq_done:
            movem.l (sp)+,d2-d7/a2-a4
            rts

pow2_rem_q14_tab:
            dc.l    16384               ; 2^0.00 * 16384
            dc.l    19484               ; 2^0.25 * 16384
            dc.l    23170               ; 2^0.50 * 16384
            dc.l    27554               ; 2^0.75 * 16384

; void mp3_dequant_long_all_asm(
;     const int32_t *is_base,    /* 48(sp) */
;     int32_t *xr_base,          /* 52(sp) */
;     const int *sf_table,       /* 56(sp) */
;     const int *scalefac_l,     /* 60(sp) */
;     const int *pretab,         /* 64(sp) */
;     int base_q,                /* 68(sp) */
;     int sf_shift,              /* 72(sp) */
;     int preflag,               /* 76(sp) */
;     int nz_end,                /* 80(sp) */
;     const uint32_t *pow43_q12  /* 84(sp) */
; );
_mp3_dequant_long_all_asm:
            movem.l d2-d7/a2-a6,-(sp)
            ; 11 regs = 44B + 4B ret = 48(sp)
            movea.l 48(sp),a0           ; a0 = is_ptr
            movea.l 52(sp),a1           ; a1 = xr_ptr
            movea.l 56(sp),a3           ; a3 = sf_table
            movea.l 60(sp),a4           ; a4 = scalefac_l
            movea.l 84(sp),a2           ; a2 = pow43_q12
            move.l  80(sp),d0           ; nz_end
            cmpi.l  #576,d0
            ble.s   .dla_nz_ok
            move.l  #576,d0
.dla_nz_ok: move.l  d0,a6               ; a6 = nz_end (clamped <= 576)

            moveq   #0,d3               ; sfb = 0
.dla_band:
            cmpi.l  #21,d3
            bgt.w   .dla_tail_zero
            move.l  d3,d0
            lsl.l   #2,d0
            move.l  (a3,d0.l),d1        ; start = sf_table[sfb]
            cmp.l   a6,d1
            bge.w   .dla_tail_zero      ; if start >= nz_end -> done
            move.l  4(a3,d0.l),d2       ; end = sf_table[sfb+1]
            cmp.l   a6,d2
            ble.s   .dla_end_ok
            move.l  a6,d2
.dla_end_ok:
            sub.l   d1,d2               ; count = end - start
            ble.w   .dla_next_band

            ; sf_val = (sfb < 21) ? (scalefac_l[sfb] + (preflag ? pretab[sfb] : 0)) : 0
            moveq   #0,d1
            cmpi.l  #21,d3
            bge.s   .dla_sf_ok
            move.l  (a4,d0.l),d1        ; scalefac_l[sfb]
            tst.l   76(sp)              ; preflag?
            beq.s   .dla_sf_ok
            movea.l 64(sp),a5
            add.l   (a5,d0.l),d1        ; + pretab[sfb]
.dla_sf_ok:
            move.l  72(sp),d0           ; sf_shift
            lsl.l   d0,d1               ; sf_val << sf_shift
            move.l  68(sp),d0           ; base_q
            sub.l   d1,d0               ; qexp = base_q - (sf_val << sf_shift)

            ; rem = qexp & 3 -> d4 = pow2_rem_q14[rem]
            move.l  d0,d1
            andi.l  #3,d1
            lsl.l   #2,d1
            lea     pow2_rem_q14_tab(pc),a5
            move.l  (a5,d1.l),d4

            asr.l   #2,d0               ; e = qexp >> 2
            moveq   #26,d7
            sub.l   d0,d7               ; rshift = 26 - e

            cmpi.l  #32,d7
            bge.s   .dla_band_zero
            tst.l   d7
            ble.w   .dla_band_lsh

            ; Normalpfad 1 <= rshift <= 31
            move.l  d4,d5
            move.l  d7,d1
            subi.l  #12,d1
            blt.s   .dla_ushl
            lsr.l   d1,d5
            bra.s   .dla_uok
.dla_ushl:  neg.l   d1
            lsl.l   d1,d5
.dla_uok:   move.l  d5,d6
            neg.l   d6                  ; d6 = -unit_q18
            move.l  d3,-(sp)
            move.l  d2,d3
            subq.l  #1,d3               ; loop counter
            moveq   #32,d2
            sub.l   d7,d2               ; d2 = 32 - rshift
.dla_loop:
            move.l  (a0)+,d0
            beq.s   .dla_z
            cmpi.l  #1,d0
            beq.s   .dla_1
            cmpi.l  #-1,d0
            beq.s   .dla_m1
            movea.l d0,a5               ; save sign
            bpl.s   .dla_abs
            neg.l   d0
.dla_abs:   cmpi.l  #8191,d0
            ble.s   .dla_lut
            move.l  #8191,d0
.dla_lut:   lsl.l   #2,d0
            move.l  (a2,d0.l),d0
            mulu.l  d4,d1:d0
            lsr.l   d7,d0
            lsl.l   d2,d1
            or.l    d1,d0
            move.l  a5,d1
            bpl.s   .dla_st
            neg.l   d0
.dla_st:    move.l  d0,(a1)+
            dbf     d3,.dla_loop
            bra.s   .dla_band_done
.dla_z:     clr.l   (a1)+
            dbf     d3,.dla_loop
            bra.s   .dla_band_done
.dla_1:     move.l  d5,(a1)+
            dbf     d3,.dla_loop
            bra.s   .dla_band_done
.dla_m1:    move.l  d6,(a1)+
            dbf     d3,.dla_loop
.dla_band_done:
            move.l  (sp)+,d3            ; restore sfb
.dla_next_band:
            addq.l  #1,d3
            bra.w   .dla_band

.dla_band_zero:
            subq.l  #1,d2
.dlaz_l:    clr.l   (a1)+
            dbf     d2,.dlaz_l
            bra.s   .dla_next_band

.dla_band_lsh:
            neg.l   d7
            move.l  d7,d0
            addi.l  #12,d0
            move.l  d4,d5
            lsl.l   d0,d5
            move.l  d5,d6
            neg.l   d6
            subq.l  #1,d2
.dlal_l:    move.l  (a0)+,d0
            beq.s   .dlal_z
            cmpi.l  #1,d0
            beq.s   .dlal_1
            cmpi.l  #-1,d0
            beq.s   .dlal_m1
            movea.l d0,a5
            bpl.s   .dlal_abs
            neg.l   d0
.dlal_abs:  cmpi.l  #8191,d0
            ble.s   .dlal_lut
            move.l  #8191,d0
.dlal_lut:  lsl.l   #2,d0
            move.l  (a2,d0.l),d0
            mulu.l  d4,d1:d0
            lsl.l   d7,d0
            move.l  a5,d1
            bpl.s   .dlal_st
            neg.l   d0
.dlal_st:   move.l  d0,(a1)+
            dbf     d2,.dlal_l
            bra.s   .dla_next_band
.dlal_z:    clr.l   (a1)+
            dbf     d2,.dlal_l
            bra.s   .dla_next_band
.dlal_1:    move.l  d5,(a1)+
            dbf     d2,.dlal_l
            bra.s   .dla_next_band
.dlal_m1:   move.l  d6,(a1)+
            dbf     d2,.dlal_l
            bra.s   .dla_next_band

.dla_tail_zero:
            ; a1 = first unused coefficient, a6 = nz_end. No stack changes.
            ; d0 = remaining longs, d1 = block counter, e0 = packed zero.
            move.l  #576,d0
            sub.l   a6,d0               ; 576 - nz_end
            ble.s   .dla_exit
            move.l  d0,d1
            lsr.l   #3,d1
            beq.s   .dlat_rest
            subq.l  #1,d1
            peor    e0,e0,e0
.dlat_blocks:
            store   e0,(a1)+
            store   e0,(a1)+
            store   e0,(a1)+
            store   e0,(a1)+
            dbf     d1,.dlat_blocks
            andi.l  #7,d0
            beq.s   .dla_exit
.dlat_rest:
            subq.l  #1,d0
            moveq   #0,d1
.dlat_l:    move.l  d1,(a1)+
            dbf     d0,.dlat_l
.dla_exit:
            movem.l (sp)+,d2-d7/a2-a6
            rts
