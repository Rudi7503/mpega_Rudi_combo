; aac_huff_asm.s
; Apollo 68080 ASM 2-step Huffman section decoders for FAAD2
; vasmm68k_mot -Fhunk -m68080 -opt-speed

            section code,code

            xdef    _aac_huff_2step_quad_sec
            xdef    _aac_huff_2step_pair_sec
            xdef    _aac_huff_bin_quad_sec
            xdef    _aac_huff_bin_pair_sec
            xdef    _aac_huff_scale_factor_asm
            xdef    _aac_decode_sf_group_asm

FLUSH_ONE   MACRO
            cmpi.l  #1,d6
            bgt.s   .fo_ok\@
            moveq   #1,d0
            bsr.w   huff_fl_refill
            bra.s   .fo_end\@
.fo_ok\@:
            lsl.l   #1,d4
            subq.l  #1,d6
.fo_end\@:
            ENDM

FLUSH_REG   MACRO
            cmp.l   d6,d0
            blt.s   .fr_ok\@
            bsr.w   huff_fl_refill
            bra.s   .fr_end\@
.fr_ok\@:
            lsl.l   d0,d4
            sub.l   d0,d6
.fr_end\@:
            ENDM

; Register convention inside loops:
;   d4 = bufa (left-aligned, d6 valid bits at MSB)
;   d5 = bufb
;   d6 = bits_left (1..32)
;   d7 = count - 1 (dbra.l)
;   a0 = sp (int16_t *)
;   a1 = root (const hcb *)
;   a2 = tab (const hcb_2_quad * or hcb_2_pair *)
;   a3 = ld (bitfile *)
;   a4 = tail (uint32_t *)
;   a5 = root_bits (5 or 6)
;   a6 = 32 - root_bits

; Shared helper: show d0 bits (1..16) -> d0
huff_show_bits:
            cmp.l   d6,d0
            bgt.s   huff_sb_split
            moveq   #32,d1
            sub.l   d0,d1
            move.l  d4,d0
            lsr.l   d1,d0
            rts
huff_sb_split:
            move.l  d0,d2               ; save n
            moveq   #32,d1
            sub.l   d0,d1               ; 32 - n
            move.l  d4,d0
            lsr.l   d1,d0               ; top bits positioned at [n-1 : n-d6]
            sub.l   d6,d2               ; rem = n - bits_left
            moveq   #32,d1
            sub.l   d2,d1               ; 32 - rem
            move.l  d5,d2
            lsr.l   d1,d2               ; bottom rem bits from bufb
            or.l    d2,d0
            rts

; Shared helper: flush d0 bits (1..31). Clobbers d0, d1.
huff_flush_bits:
            cmp.l   d6,d0
            bge.s   huff_fl_refill
            lsl.l   d0,d4
            sub.l   d0,d6
            rts
huff_fl_refill:
            sub.l   d6,d0               ; rem = n - bits_left (0..30)
            move.l  d5,d4               ; bufa = bufb
            move.l  28(a3),d1           ; bytes_left
            cmpi.l  #4,d1
            blt.s   .fl_tail
            move.l  (a4)+,d5            ; bufb = *tail++
            subq.l  #4,d1
            move.l  d1,28(a3)
.fl_shift:
            moveq   #32,d6
            sub.l   d0,d6               ; bits_left = 32 - rem
            lsl.l   d0,d4
            rts
.fl_tail:
            moveq   #0,d5
            tst.l   d1
            beq.s   .fl_t0
            cmpi.l  #1,d1
            beq.s   .fl_t1
            cmpi.l  #2,d1
            beq.s   .fl_t2
            move.l  (a4)+,d5
            clr.b   d5
            bra.s   .fl_tclr
.fl_t2:
            move.w  (a4),d5
            swap    d5
.fl_t0:
            addq.l  #4,a4
            bra.s   .fl_tclr
.fl_t1:
            move.b  (a4),d5
            lsl.l   #8,d5
            swap    d5
            addq.l  #4,a4
.fl_tclr:
            clr.l   28(a3)
            bra.s   .fl_shift

; Load bitfile state into d4, d5, d6, a4
huff_load_bits:
            movea.l 4(a3),a4            ; tail
            move.l  12(a3),d4           ; bufa
            move.l  16(a3),d5           ; bufb
            move.l  20(a3),d6           ; bits_left
            bne.s   .lb_ok
            moveq   #1,d0
            ; if bits_left==0, refill once (rare)
            move.l  d5,d4
            move.l  28(a3),d1
            cmpi.l  #4,d1
            blt.s   .lb_tail
            move.l  (a4)+,d5
            subq.l  #4,d1
            move.l  d1,28(a3)
            moveq   #32,d6
            rts
.lb_tail:
            moveq   #0,d0
            bsr.s   huff_fl_refill
            rts
.lb_ok:
            moveq   #32,d0
            sub.l   d6,d0
            lsl.l   d0,d4               ; left-align bufa
            rts

; Save bitfile state from d4, d5, d6, a4
huff_save_bits:
            moveq   #32,d0
            sub.l   d6,d0
            lsr.l   d0,d4               ; right-align bufa
            move.l  d4,12(a3)
            move.l  d5,16(a3)
            move.l  d6,20(a3)
            move.l  a4,4(a3)
            rts

; uint8_t aac_huff_2step_quad_sec(bitfile *ld, int16_t *sp, uint32_t count,
;                                 const hcb *root, uint32_t root_bits,
;                                 const hcb_2_quad *tab, uint32_t has_sign);
_aac_huff_2step_quad_sec:
            movem.l d2-d7/a2-a6,-(sp)
            ; 11 regs = 44B + 4B ret = 48(sp)
            movea.l 48(sp),a3           ; ld
            tst.b   32(a3)              ; ld->error != 0?
            bne.w   .hq_err_ret

            movea.l 52(sp),a0           ; sp
            move.l  56(sp),d7           ; count
            subq.l  #1,d7
            blt.w   .hq_ok_ret
            movea.l 60(sp),a1           ; root
            movea.l 64(sp),a5           ; root_bits
            moveq   #32,d0
            sub.l   a5,d0
            movea.l d0,a6               ; 32 - root_bits
            movea.l 68(sp),a2           ; tab

            bsr.w   huff_load_bits

.hq_loop:
            ; cw = showbits(root_bits)
            move.l  a5,d0
            cmp.l   d6,d0
            bgt.s   .hq_cw_split
            move.l  d4,d0
            move.l  a6,d1
            lsr.l   d1,d0
            bra.s   .hq_cw_ok
.hq_cw_split:
            bsr.w   huff_sb_split
.hq_cw_ok:
            add.l   d0,d0               ; cw * 2
            moveq   #0,d3
            move.b  0(a1,d0.l),d3       ; offset
            moveq   #0,d1
            move.b  1(a1,d0.l),d1       ; extra_bits
            beq.s   .hq_no_extra

            ; extra_bits != 0: flush(root_bits), offset += showbits(extra_bits), flush(tab[offset].bits - root_bits)
            move.l  d1,-(sp)            ; save extra_bits
            move.l  a5,d0
            FLUSH_REG
            move.l  (sp)+,d0            ; extra_bits
            bsr.w   huff_show_bits
            add.l   d0,d3               ; offset += extra
            move.l  d3,d0
            lsl.l   #2,d0
            add.l   d3,d0               ; offset * 5
            moveq   #0,d1
            move.b  0(a2,d0.l),d1       ; tab[offset].bits
            sub.l   a5,d1               ; - root_bits
            move.l  d0,-(sp)            ; save offset*5
            move.l  d1,d0
            FLUSH_REG
            move.l  (sp)+,d0
            bra.s   .hq_emit

.hq_no_extra:
            move.l  d3,d0
            lsl.l   #2,d0
            add.l   d3,d0               ; offset * 5
            moveq   #0,d1
            move.b  0(a2,d0.l),d1       ; tab[offset].bits
            move.l  d0,-(sp)
            move.l  d1,d0
            FLUSH_REG
            move.l  (sp)+,d0

.hq_emit:
            move.b  1(a2,d0.l),d1
            ext.w   d1
            move.w  d1,(a0)+
            move.b  2(a2,d0.l),d1
            ext.w   d1
            move.w  d1,(a0)+
            move.b  3(a2,d0.l),d1
            ext.w   d1
            move.w  d1,(a0)+
            move.b  4(a2,d0.l),d1
            ext.w   d1
            move.w  d1,(a0)+

            tst.l   72(sp)              ; has_sign?
            beq.s   .hq_next

            tst.w   -8(a0)
            beq.s   .hq_s1
            tst.l   d4
            bpl.s   .hq_s0f
            neg.w   -8(a0)
.hq_s0f:
            FLUSH_ONE
.hq_s1:
            tst.w   -6(a0)
            beq.s   .hq_s2
            tst.l   d4
            bpl.s   .hq_s1f
            neg.w   -6(a0)
.hq_s1f:
            FLUSH_ONE
.hq_s2:
            tst.w   -4(a0)
            beq.s   .hq_s3
            tst.l   d4
            bpl.s   .hq_s2f
            neg.w   -4(a0)
.hq_s2f:
            FLUSH_ONE
.hq_s3:
            tst.w   -2(a0)
            beq.s   .hq_next
            tst.l   d4
            bpl.s   .hq_s3f
            neg.w   -2(a0)
.hq_s3f:
            FLUSH_ONE

.hq_next:
            dbra.l  d7,.hq_loop
            bsr.w   huff_save_bits
.hq_ok_ret:
            moveq   #0,d0
            movem.l (sp)+,d2-d7/a2-a6
            rts
.hq_err_ret:
            moveq   #0,d0
            movem.l (sp)+,d2-d7/a2-a6
            rts

; uint8_t aac_huff_2step_pair_sec(bitfile *ld, int16_t *sp, uint32_t count,
;                                 const hcb *root, uint32_t root_bits,
;                                 const hcb_2_pair *tab, uint32_t has_sign,
;                                 uint32_t is_cb11);
_aac_huff_2step_pair_sec:
            movem.l d2-d7/a2-a6,-(sp)
            ; 11 regs = 44B + 4B ret = 48(sp)
            movea.l 48(sp),a3           ; ld
            tst.b   32(a3)
            bne.w   .hp_ok_ret

            movea.l 52(sp),a0           ; sp
            move.l  56(sp),d7           ; count
            subq.l  #1,d7
            blt.w   .hp_ok_ret
            movea.l 60(sp),a1           ; root
            movea.l 64(sp),a5           ; root_bits
            moveq   #32,d0
            sub.l   a5,d0
            movea.l d0,a6               ; 32 - root_bits
            movea.l 68(sp),a2           ; tab

            bsr.w   huff_load_bits

.hp_loop:
            move.l  a5,d0
            cmp.l   d6,d0
            bgt.s   .hp_cw_split
            move.l  d4,d0
            move.l  a6,d1
            lsr.l   d1,d0
            bra.s   .hp_cw_ok
.hp_cw_split:
            bsr.w   huff_sb_split
.hp_cw_ok:
            add.l   d0,d0               ; cw * 2
            moveq   #0,d3
            move.b  0(a1,d0.l),d3       ; offset
            moveq   #0,d1
            move.b  1(a1,d0.l),d1       ; extra_bits
            beq.s   .hp_no_extra

            move.l  d1,-(sp)
            move.l  a5,d0
            FLUSH_REG
            move.l  (sp)+,d0
            bsr.w   huff_show_bits
            add.l   d0,d3               ; offset += extra
            move.l  d3,d0
            add.l   d0,d0
            add.l   d3,d0               ; offset * 3
            moveq   #0,d1
            move.b  0(a2,d0.l),d1       ; tab[offset].bits
            sub.l   a5,d1
            move.l  d0,-(sp)
            move.l  d1,d0
            FLUSH_REG
            move.l  (sp)+,d0
            bra.s   .hp_emit

.hp_no_extra:
            move.l  d3,d0
            add.l   d0,d0
            add.l   d3,d0               ; offset * 3
            moveq   #0,d1
            move.b  0(a2,d0.l),d1       ; tab[offset].bits
            move.l  d0,-(sp)
            move.l  d1,d0
            FLUSH_REG
            move.l  (sp)+,d0

.hp_emit:
            move.b  1(a2,d0.l),d1
            ext.w   d1
            move.w  d1,(a0)+
            move.b  2(a2,d0.l),d1
            ext.w   d1
            move.w  d1,(a0)+

            tst.l   72(sp)              ; has_sign?
            beq.s   .hp_next

            tst.w   -4(a0)
            beq.s   .hp_s1
            tst.l   d4
            bpl.s   .hp_s0f
            neg.w   -4(a0)
.hp_s0f:
            FLUSH_ONE
.hp_s1:
            tst.w   -2(a0)
            beq.s   .hp_chk11
            tst.l   d4
            bpl.s   .hp_s1f
            neg.w   -2(a0)
.hp_s1f:
            FLUSH_ONE

.hp_chk11:
            tst.l   76(sp)              ; is_cb11?
            beq.s   .hp_next

            ; Check escape on sp[-2] (-4(a0)) and sp[-1] (-2(a0))
            move.w  -4(a0),d0
            cmpi.w  #16,d0
            beq.s   .hp_esc0_pos
            cmpi.w  #-16,d0
            bne.s   .hp_esc1
            moveq   #1,d3               ; neg = 1
            bra.s   .hp_do_esc0
.hp_esc0_pos:
            moveq   #0,d3               ; neg = 0
.hp_do_esc0:
            bsr.s   .get_escape
            tst.b   d1
            bne.s   .hp_esc_err
            move.w  d0,-4(a0)

.hp_esc1:
            move.w  -2(a0),d0
            cmpi.w  #16,d0
            beq.s   .hp_esc1_pos
            cmpi.w  #-16,d0
            bne.s   .hp_next
            moveq   #1,d3
            bra.s   .hp_do_esc1
.hp_esc1_pos:
            moveq   #0,d3
.hp_do_esc1:
            bsr.s   .get_escape
            tst.b   d1
            bne.s   .hp_esc_err
            move.w  d0,-2(a0)

.hp_next:
            dbra.l  d7,.hp_loop
            bsr.w   huff_save_bits
.hp_ok_ret:
            moveq   #0,d0
            movem.l (sp)+,d2-d7/a2-a6
            rts

.hp_esc_err:
            bsr.w   huff_save_bits
            moveq   #10,d0
            movem.l (sp)+,d2-d7/a2-a6
            rts

; Escape decoder: d3 = neg (0 or 1). Returns d0 = int16_t val, d1 = err (0 or 10)
.get_escape:
            moveq   #4,d2               ; i = 4
.ge_ones:
            tst.l   d4                  ; next bit == 0?
            bpl.s   .ge_zero
            moveq   #1,d0
            bsr.w   huff_flush_bits
            addq.l  #1,d2
            cmpi.l  #16,d2
            blt.s   .ge_ones
            moveq   #10,d1
            rts
.ge_zero:
            moveq   #1,d0
            bsr.w   huff_flush_bits         ; flush the terminating 0 bit
            move.l  d2,-(sp)            ; save i (huff_sb_split clobbers d2!)
            move.l  d2,d0
            bsr.w   huff_show_bits          ; off = showbits(i)
            move.l  (sp),d2             ; restore i
            move.l  d0,(sp)             ; save off
            move.l  d2,d0
            bsr.w   huff_flush_bits         ; flush(i)
            move.l  (sp)+,d0            ; restore off
            moveq   #1,d1
            lsl.l   d2,d1               ; 1 << i
            or.l    d1,d0               ; off | (1 << i)
            tst.l   d3
            beq.s   .ge_pos
            neg.w   d0
.ge_pos:
            moveq   #0,d1
            rts

; uint8_t aac_huff_bin_quad_sec(bitfile *ld, int16_t *sp, uint32_t count,
;                               const hcb_bin_quad *tab);
_aac_huff_bin_quad_sec:
            movem.l d2-d7/a2-a4,-(sp)
            ; 9 regs = 36B + 4B ret = 40(sp)
            movea.l 40(sp),a3           ; ld
            tst.b   32(a3)
            bne.w   .hbq_ret
            movea.l 44(sp),a0           ; sp
            move.l  48(sp),d7           ; count
            subq.l  #1,d7
            blt.w   .hbq_ret
            movea.l 52(sp),a2           ; tab

            bsr.w   huff_load_bits
.hbq_loop:
            moveq   #0,d3               ; offset = 0
.hbq_walk:
            move.l  d3,d0
            lsl.l   #2,d0
            add.l   d3,d0               ; offset * 5
            tst.b   0(a2,d0.l)          ; is_leaf?
            bne.s   .hbq_leaf
            tst.l   d4                  ; b = MSB(d4)
            bmi.s   .hbq_b1
            move.b  1(a2,d0.l),d1
            bra.s   .hbq_step
.hbq_b1:
            move.b  2(a2,d0.l),d1
.hbq_step:
            ext.w   d1
            ext.l   d1
            add.l   d1,d3               ; offset += data[b]
            moveq   #1,d0
            bsr.w   huff_flush_bits
            bra.s   .hbq_walk
.hbq_leaf:
            move.b  1(a2,d0.l),d1
            ext.w   d1
            move.w  d1,(a0)+
            move.b  2(a2,d0.l),d1
            ext.w   d1
            move.w  d1,(a0)+
            move.b  3(a2,d0.l),d1
            ext.w   d1
            move.w  d1,(a0)+
            move.b  4(a2,d0.l),d1
            ext.w   d1
            move.w  d1,(a0)+

            ; cb=3 always has sign bits
            tst.w   -8(a0)
            beq.s   .hbq_s1
            tst.l   d4
            bpl.s   .hbq_s0f
            neg.w   -8(a0)
.hbq_s0f:
            moveq   #1,d0
            bsr.w   huff_flush_bits
.hbq_s1:
            tst.w   -6(a0)
            beq.s   .hbq_s2
            tst.l   d4
            bpl.s   .hbq_s1f
            neg.w   -6(a0)
.hbq_s1f:
            moveq   #1,d0
            bsr.w   huff_flush_bits
.hbq_s2:
            tst.w   -4(a0)
            beq.s   .hbq_s3
            tst.l   d4
            bpl.s   .hbq_s2f
            neg.w   -4(a0)
.hbq_s2f:
            moveq   #1,d0
            bsr.w   huff_flush_bits
.hbq_s3:
            tst.w   -2(a0)
            beq.s   .hbq_next
            tst.l   d4
            bpl.s   .hbq_s3f
            neg.w   -2(a0)
.hbq_s3f:
            moveq   #1,d0
            bsr.w   huff_flush_bits
.hbq_next:
            dbra.l  d7,.hbq_loop
            bsr.w   huff_save_bits
.hbq_ret:
            moveq   #0,d0
            movem.l (sp)+,d2-d7/a2-a4
            rts

; uint8_t aac_huff_bin_pair_sec(bitfile *ld, int16_t *sp, uint32_t count,
;                               const hcb_bin_pair *tab, uint32_t has_sign);
_aac_huff_bin_pair_sec:
            movem.l d2-d7/a2-a4,-(sp)
            ; 9 regs = 36B + 4B ret = 40(sp)
            movea.l 40(sp),a3           ; ld
            tst.b   32(a3)
            bne.s   .hbp_ret
            movea.l 44(sp),a0           ; sp
            move.l  48(sp),d7           ; count
            subq.l  #1,d7
            blt.s   .hbp_ret
            movea.l 52(sp),a2           ; tab

            bsr.w   huff_load_bits
.hbp_loop:
            moveq   #0,d3               ; offset = 0
.hbp_walk:
            move.l  d3,d0
            add.l   d0,d0
            add.l   d3,d0               ; offset * 3
            tst.b   0(a2,d0.l)          ; is_leaf?
            bne.s   .hbp_leaf
            tst.l   d4                  ; b = MSB(d4)
            bmi.s   .hbp_b1
            move.b  1(a2,d0.l),d1
            bra.s   .hbp_step
.hbp_b1:
            move.b  2(a2,d0.l),d1
.hbp_step:
            ext.w   d1
            ext.l   d1
            add.l   d1,d3
            moveq   #1,d0
            bsr.w   huff_flush_bits
            bra.s   .hbp_walk
.hbp_leaf:
            move.b  1(a2,d0.l),d1
            ext.w   d1
            move.w  d1,(a0)+
            move.b  2(a2,d0.l),d1
            ext.w   d1
            move.w  d1,(a0)+

            tst.l   56(sp)              ; has_sign?
            beq.s   .hbp_next
            tst.w   -4(a0)
            beq.s   .hbp_s1
            tst.l   d4
            bpl.s   .hbp_s0f
            neg.w   -4(a0)
.hbp_s0f:
            moveq   #1,d0
            bsr.w   huff_flush_bits
.hbp_s1:
            tst.w   -2(a0)
            beq.s   .hbp_next
            tst.l   d4
            bpl.s   .hbp_s1f
            neg.w   -2(a0)
.hbp_s1f:
            moveq   #1,d0
            bsr.w   huff_flush_bits
.hbp_next:
            dbra.l  d7,.hbp_loop
            bsr.w   huff_save_bits
.hbp_ret:
            moveq   #0,d0
            movem.l (sp)+,d2-d7/a2-a4
            rts

; int32_t aac_huff_scale_factor_asm(bitfile *ld, const int8_t *hcb_sf);
_aac_huff_scale_factor_asm:
            movem.l d2-d6/a2-a4,-(sp)
            ; 8 regs = 32B + 4B ret = 36(sp)
            movea.l 36(sp),a3           ; ld
            movea.l 40(sp),a2           ; hcb_sf
            bsr.w   huff_load_bits
            moveq   #0,d3               ; offset = 0
.hsf_loop:
            move.l  d3,d0
            add.l   d0,d0               ; offset * 2
            tst.b   1(a2,d0.l)          ; hcb_sf[offset][1] == 0?
            beq.s   .hsf_done
            tst.l   d4                  ; b = MSB(d4)
            bmi.s   .hsf_b1
            move.b  0(a2,d0.l),d1
            bra.s   .hsf_step
.hsf_b1:
            move.b  1(a2,d0.l),d1
.hsf_step:
            ext.w   d1
            ext.l   d1
            add.l   d1,d3
            moveq   #1,d0
            bsr.w   huff_flush_bits
            bra.s   .hsf_loop
.hsf_done:
            move.b  0(a2,d0.l),d2
            ext.w   d2
            ext.l   d2
            bsr.w   huff_save_bits
            move.l  d2,d0
            movem.l (sp)+,d2-d6/a2-a4
            rts

; uint8_t aac_decode_sf_group_asm(bitfile *ld, const uint8_t *sfb_cb,
;                                 int16_t *scale_factors, uint32_t max_sfb,
;                                 int32_t *state, const int8_t *hcb_sf,
;                                 uint32_t sf_max);
; state[0]=scale_factor, state[1]=is_position, state[2]=noise_energy, state[3]=noise_pcm_flag
_aac_decode_sf_group_asm:
            movem.l d2-d7/a2-a6,-(sp)
            ; 11 regs = 44B + 4B ret = 48(sp)
            ; 48=ld, 52=sfb_cb, 56=scale_factors, 60=max_sfb, 64=state, 68=hcb_sf, 72=sf_max
            move.l  60(sp),d7           ; max_sfb
            subq.l  #1,d7
            blt.w   .sfg_ok_nolb
            movea.l 48(sp),a3           ; ld
            movea.l 52(sp),a0           ; sfb_cb
            movea.l 56(sp),a1           ; scale_factors
            movea.l 68(sp),a2           ; hcb_sf
            movea.l 64(sp),a5           ; state
            movea.l 72(sp),a6           ; sf_max

            bsr.w   huff_load_bits

.sfg_loop:
            moveq   #0,d0
            move.b  (a0)+,d0            ; cb = sfb_cb[sfb]
            beq.s   .sfg_zero
            cmpi.b  #13,d0              ; NOISE_HCB
            beq.s   .sfg_noise
            cmpi.b  #14,d0              ; INTENSITY_HCB2
            beq.s   .sfg_is
            cmpi.b  #15,d0              ; INTENSITY_HCB
            beq.s   .sfg_is

            ; Spectral book: decode huffman_scale_factor
            bsr.s   .sfg_huff
            subi.l  #60,d2
            add.l   (a5),d2             ; scale_factor += t - 60
            bmi.s   .sfg_err4
            cmpi.l  #255,d2
            bgt.s   .sfg_err4
            move.l  d2,(a5)             ; save scale_factor
            move.l  a6,d0               ; sf_max
            cmp.l   d0,d2
            ble.s   .sfg_sf_ok
            move.l  d0,d2
.sfg_sf_ok:
            move.w  d2,(a1)+
            dbra    d7,.sfg_loop
            bra.s   .sfg_done

.sfg_zero:
            clr.w   (a1)+
            dbra    d7,.sfg_loop
            bra.s   .sfg_done

.sfg_is:
            bsr.s   .sfg_huff
            subi.l  #60,d2
            add.l   4(a5),d2            ; is_position += t - 60
            move.l  d2,4(a5)
            move.w  d2,(a1)+
            dbra    d7,.sfg_loop
            bra.s   .sfg_done

.sfg_noise:
            tst.l   12(a5)              ; noise_pcm_flag?
            beq.s   .sfg_noise_huff
            clr.l   12(a5)
            moveq   #9,d0
            bsr.w   huff_show_bits
            move.l  d0,d2
            subi.l  #256,d2
            moveq   #9,d0
            FLUSH_REG
            bra.s   .sfg_noise_add
.sfg_noise_huff:
            bsr.s   .sfg_huff
            subi.l  #60,d2
.sfg_noise_add:
            add.l   8(a5),d2            ; noise_energy += t
            move.l  d2,8(a5)
            move.w  d2,(a1)+
            dbra    d7,.sfg_loop

.sfg_done:
            bsr.w   huff_save_bits
.sfg_ok_nolb:
            moveq   #0,d0
            movem.l (sp)+,d2-d7/a2-a6
            rts

.sfg_err4:
            bsr.w   huff_save_bits
            moveq   #4,d0
            movem.l (sp)+,d2-d7/a2-a6
            rts

; Helper: decode 1 scalefactor from a2=hcb_sf -> d2
.sfg_huff:
            moveq   #0,d3
.sfg_hl:
            move.l  d3,d0
            add.l   d0,d0
            tst.b   1(a2,d0.l)
            beq.s   .sfg_hd
            tst.l   d4
            bmi.s   .sfg_hb1
            move.b  0(a2,d0.l),d1
            bra.s   .sfg_hs
.sfg_hb1:
            move.b  1(a2,d0.l),d1
.sfg_hs:
            ext.w   d1
            ext.l   d1
            add.l   d1,d3
            FLUSH_ONE
            bra.s   .sfg_hl
.sfg_hd:
            move.b  0(a2,d0.l),d2
            ext.w   d2
            ext.l   d2
            rts
            end
