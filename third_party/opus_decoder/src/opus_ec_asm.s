; opus_ec_asm.s
; Apollo 68080 Entropy Decoder (range coder) in compact ASM
; vasmm68k_mot -Fhunk -m68080 -opt-speed
; ABI: d0,d1,a0,a1 volatile; d2-d7,a2-a6 callee-saved
;
; struct ec_ctx offsets:
;   0: buf (uint8_t*)   4: storage      8: end_offs    12: end_window
;  16: nend_bits       20: nbits_total 24: offs        28: rng
;  32: val             36: ext         40: rem         44: error

            section code,code

            xref    _SMALL_DIV_TABLE

            xdef    _ec_decode
            xdef    _ec_decode_bin
            xdef    _ec_dec_update
            xdef    _ec_dec_bit_logp
            xdef    _ec_dec_icdf
            xdef    _ec_dec_icdf16
            xdef    _ec_dec_uint
            xdef    _ec_dec_bits

; Internal: d0 = n, d1 = d -> d0 = n / d (uses SMALL_DIV_TABLE for d <= 256)
; Preserves d4-d7, a0, a2-a6; clobbers d0-d3, a1
celt_udiv_sub:
            cmpi.l  #256,d1
            bls.s   .ud_small
            divu.l  d1,d0
            rts
.ud_small:
            move.l  d1,d2
            neg.l   d2
            and.l   d1,d2               ; d & -d
            bfffo   d2{#0:#32},d3
            moveq   #32,d2
            sub.l   d3,d2               ; t = EC_ILOG(d & -d)
            move.l  d1,d3
            lsr.l   d2,d3               ; d >> t
            lsl.l   #2,d3
            lea     _SMALL_DIV_TABLE,a1
            move.l  (a1,d3.l),d3        ; tbl
            subq.l  #1,d2               ; t - 1
            movea.l d0,a1               ; save n
            lsr.l   d2,d0               ; n >> (t - 1)
            mulu.l  d3,d2:d0            ; d2 = q = (tbl * (n >> (t-1))) >> 32
            move.l  d2,d3
            mulu.l  d1,d3               ; q * d
            move.l  a1,d0               ; n
            sub.l   d3,d0               ; n - q * d
            cmp.l   d1,d0               ; >= d ?
            bcs.s   .ud_done
            addq.l  #1,d2
.ud_done:
            move.l  d2,d0
            rts

; unsigned ec_decode(ec_dec *_this, unsigned _ft);
_ec_decode:
            movem.l d2-d3,-(sp)
            movea.l 12(sp),a0           ; _this
            move.l  16(sp),d1           ; _ft
            move.l  28(a0),d0           ; rng
            move.l  16(sp),d1           ; _ft
            cmpi.l  #2,d1
            bne.s   .dec_gen
            lsr.l   #1,d0               ; ext = rng >> 1
            move.l  d0,36(a0)
            move.l  32(a0),d1           ; val
            cmp.l   d0,d1
            bcs.s   .dec2_s1
            moveq   #0,d0
            movem.l (sp)+,d2-d3
            rts
.dec2_s1:
            moveq   #1,d0
            movem.l (sp)+,d2-d3
            rts
.dec_gen:
            bsr.w   celt_udiv_sub       ; d0 = ext = celt_udiv(rng, _ft)
            move.l  d0,36(a0)           ; _this->ext = ext
            move.l  32(a0),d1           ; val
            cmp.l   d0,d1               ; if (val < ext) s = 0
            bcs.s   .dec_s0
            divu.l  d0,d1               ; s = val / ext
            addq.l  #1,d1               ; s + 1
            move.l  16(sp),d0           ; _ft
            cmp.l   d0,d1               ; EC_MINI(s+1, _ft)
            bls.s   .dec_ok
            move.l  d0,d1
.dec_ok:
            sub.l   d1,d0               ; _ft - EC_MINI(s+1, _ft)
            movem.l (sp)+,d2-d3
            rts
.dec_s0:
            move.l  16(sp),d0
            subq.l  #1,d0               ; _ft - 1
            movem.l (sp)+,d2-d3
            rts

; unsigned ec_decode_bin(ec_dec *_this, unsigned _bits);
_ec_decode_bin:
            move.l  d2,-(sp)
            movea.l 8(sp),a0
            move.l  12(sp),d1           ; _bits
            move.l  28(a0),d0           ; rng
            lsr.l   d1,d0               ; ext = rng >> _bits
            move.l  d0,36(a0)
            move.l  32(a0),d2           ; val
            divu.l  d0,d2               ; s = val / ext
            moveq   #1,d0
            lsl.l   d1,d0               ; ft = 1 << _bits
            addq.l  #1,d2
            cmp.l   d0,d2
            bls.s   .db_ok
            move.l  d0,d2
.db_ok:
            sub.l   d2,d0
            move.l  (sp)+,d2
            rts

; Internal: normalize ec_dec in a0 (preserves d4-d7/a2-a6, clobbers d0-d3/a1)
ec_norm_sub:
            move.l  28(a0),d0           ; rng
            cmpi.l  #$00800000,d0
            bhi.s   .norm_ret
            move.l  32(a0),d1           ; val
.norm_loop:
            addq.l  #8,20(a0)           ; nbits_total += 8
            lsl.l   #8,d0               ; rng <<= 8
            move.l  40(a0),d2           ; sym = rem
            lsl.l   #8,d2               ; sym << 8
            move.l  24(a0),d3           ; offs
            cmp.l   4(a0),d3
            bcc.s   .norm_eof
            movea.l (a0),a1             ; buf
            adda.l  d3,a1
            addq.l  #1,d3
            move.l  d3,24(a0)           ; offs++
            moveq   #0,d3
            move.b  (a1),d3             ; rem = buf[offs++]
            bra.s   .norm_got_rem
.norm_eof:
            moveq   #0,d3
.norm_got_rem:
            move.l  d3,40(a0)
            or.l    d3,d2
            lsr.l   #1,d2
            not.l   d2
            andi.l  #$000000FF,d2
            lsl.l   #8,d1
            add.l   d2,d1
            andi.l  #$7FFFFFFF,d1
            cmpi.l  #$00800000,d0
            bls.s   .norm_loop
            move.l  d0,28(a0)
            move.l  d1,32(a0)
.norm_ret:
            rts

; void ec_dec_update(ec_dec *_this, unsigned _fl, unsigned _fh, unsigned _ft);
_ec_dec_update:
            movem.l d2-d3,-(sp)
            ; 8B + 4B ret = 12(sp)
            movea.l 12(sp),a0           ; _this
            move.l  16(sp),d0           ; _fl
            move.l  20(sp),d1           ; _fh
            move.l  24(sp),d2           ; _ft
            move.l  36(a0),d3           ; ext
            sub.l   d1,d2               ; _ft - _fh
            mulu.l  d3,d2               ; s = ext * (_ft - _fh)
            sub.l   d2,32(a0)           ; _this->val -= s
            tst.l   d0
            beq.s   .upd_fl0
            sub.l   d0,d1               ; _fh - _fl
            mulu.l  d3,d1
            move.l  d1,28(a0)
            bra.s   .upd_norm
.upd_fl0:
            sub.l   d2,28(a0)
.upd_norm:
            bsr.s   ec_norm_sub
            movem.l (sp)+,d2-d3
            rts

; int ec_dec_bit_logp(ec_dec *_this, unsigned _logp);
_ec_dec_bit_logp:
            movem.l d2-d4,-(sp)
            ; 12B + 4B ret = 16(sp)
            movea.l 16(sp),a0           ; _this
            move.l  20(sp),d3           ; _logp
            move.l  28(a0),d0           ; r = rng
            move.l  32(a0),d1           ; d = val
            move.l  d0,d2
            lsr.l   d3,d2               ; s = r >> _logp
            cmp.l   d2,d1               ; d < s ?
            bcs.s   .bl_one
            sub.l   d2,d1
            move.l  d1,32(a0)           ; val = d - s
            sub.l   d2,d0
            move.l  d0,28(a0)           ; rng = r - s
            moveq   #0,d4               ; ret = 0
            bra.s   .bl_norm
.bl_one:
            move.l  d2,28(a0)           ; rng = s
            moveq   #1,d4               ; ret = 1
.bl_norm:
            bsr.s   ec_norm_sub
            move.l  d4,d0
            movem.l (sp)+,d2-d4
            rts

; int ec_dec_icdf(ec_dec *_this, const unsigned char *_icdf, unsigned _ftb);
_ec_dec_icdf:
            movem.l d2-d5,-(sp)
            ; 16B + 4B ret = 20(sp)
            movea.l 20(sp),a0           ; _this
            movea.l 24(sp),a1           ; _icdf
            move.l  28(sp),d3           ; _ftb
            move.l  28(a0),d0           ; s = rng
            move.l  32(a0),d1           ; d = val
            move.l  d0,d2
            lsr.l   d3,d2               ; r = s >> _ftb
            moveq   #-1,d4              ; ret = -1
.icdf_loop:
            move.l  d0,d5               ; t = s
            addq.l  #1,d4
            moveq   #0,d0
            move.b  (a1)+,d0
            mulu.l  d2,d0               ; s = r * _icdf[++ret]
            cmp.l   d0,d1               ; while (d < s)
            bcs.s   .icdf_loop
            sub.l   d0,d1
            move.l  d1,32(a0)           ; val = d - s
            sub.l   d0,d5
            move.l  d5,28(a0)           ; rng = t - s
            bsr.w   ec_norm_sub
            move.l  d4,d0
            movem.l (sp)+,d2-d5
            rts

; int ec_dec_icdf16(ec_dec *_this, const opus_uint16 *_icdf, unsigned _ftb);
_ec_dec_icdf16:
            movem.l d2-d5,-(sp)
            ; 16B + 4B ret = 20(sp)
            movea.l 20(sp),a0           ; _this
            movea.l 24(sp),a1           ; _icdf
            move.l  28(sp),d3           ; _ftb
            move.l  28(a0),d0           ; s = rng
            move.l  32(a0),d1           ; d = val
            move.l  d0,d2
            lsr.l   d3,d2               ; r = s >> _ftb
            moveq   #-1,d4              ; ret = -1
.icdf16_loop:
            move.l  d0,d5               ; t = s
            addq.l  #1,d4
            moveq   #0,d0
            move.w  (a1)+,d0
            mulu.l  d2,d0
            cmp.l   d0,d1
            bcs.s   .icdf16_loop
            sub.l   d0,d1
            move.l  d1,32(a0)
            sub.l   d0,d5
            move.l  d5,28(a0)
            bsr.w   ec_norm_sub
            move.l  d4,d0
            movem.l (sp)+,d2-d5
            rts

; opus_uint32 ec_dec_bits(ec_dec *_this, unsigned _bits);
_ec_dec_bits:
            movem.l d2-d3,-(sp)
            ; 8B + 4B ret = 12(sp)
            movea.l 12(sp),a0           ; _this
            move.l  16(sp),d2           ; _bits
            bsr.s   ec_dec_bits_sub
            movem.l (sp)+,d2-d3
            rts

; Internal: a0=_this, d2=_bits -> returns ret in d0 (preserves d4-d7, clobbers d0-d3, a1)
ec_dec_bits_sub:
            move.l  d4,-(sp)
            move.l  12(a0),d0           ; window = end_window
            move.l  16(a0),d1           ; available = nend_bits
            cmp.l   d2,d1               ; (unsigned)available < _bits ?
            bcc.s   .dbits_have
            move.l  8(a0),d3            ; end_offs
.dbits_loop:
            cmp.l   4(a0),d3            ; end_offs < storage ?
            bcc.s   .dbits_eof
            addq.l  #1,d3
            movea.l (a0),a1             ; buf
            adda.l  4(a0),a1            ; buf + storage
            suba.l  d3,a1               ; &buf[storage - ++end_offs]
            moveq   #0,d4
            move.b  (a1),d4
            lsl.l   d1,d4
            or.l    d4,d0               ; window |= byte << available
.dbits_eof:
            addq.l  #8,d1               ; available += 8
            cmpi.l  #24,d1              ; while (available <= 24)
            ble.s   .dbits_loop
            move.l  d3,8(a0)            ; save end_offs
.dbits_have:
            moveq   #1,d3
            lsl.l   d2,d3
            subq.l  #1,d3               ; (1 << _bits) - 1
            and.l   d0,d3               ; ret = window & mask
            lsr.l   d2,d0               ; window >>= _bits
            sub.l   d2,d1               ; available -= _bits
            move.l  d0,12(a0)           ; end_window = window
            move.l  d1,16(a0)           ; nend_bits = available
            add.l   d2,20(a0)           ; nbits_total += _bits
            move.l  d3,d0
            move.l  (sp)+,d4
            rts

; opus_uint32 ec_dec_uint(ec_dec *_this, opus_uint32 _ft);
_ec_dec_uint:
            movem.l d2-d6,-(sp)
            ; 20B + 4B ret = 24(sp)
            movea.l 24(sp),a0           ; _this
            move.l  28(sp),d4           ; _ft
            subq.l  #1,d4               ; _ft--
            beq.s   .uint_ft1
            cmpi.l  #1,d4               ; _ft == 2 ?
            bne.s   .uint_gt2
            move.l  28(a0),d0           ; rng
            lsr.l   #1,d0               ; ext = rng >> 1
            move.l  32(a0),d1           ; val
            cmp.l   d0,d1
            bcs.s   .u2_s1
            sub.l   d0,d1
            move.l  d1,32(a0)           ; val -= ext
            sub.l   d0,28(a0)           ; rng -= ext
            moveq   #0,d5
            bra.w   .u8_norm
.u2_s1:
            move.l  d0,28(a0)           ; rng = ext
            moveq   #1,d5
            bra.w   .u8_norm
.uint_gt2:
            bfffo   d4{#0:#32},d5
            moveq   #32,d6
            sub.l   d5,d6               ; ftb = EC_ILOG(_ft)
            cmpi.l  #8,d6               ; ftb > EC_UINT_BITS (8) ?
            bgt.s   .uint_gt8

            ; ftb <= 8: _ft++
            addq.l  #1,d4
            move.l  28(a0),d0           ; rng
            move.l  d4,d1               ; _ft (<= 256)
            bsr.w   celt_udiv_sub       ; d0 = ext
            move.l  d0,d3               ; ext
            move.l  32(a0),d1           ; val
            divu.l  d3,d1               ; s = val / ext
            addq.l  #1,d1
            cmp.l   d4,d1
            bls.s   .u8_ok
            move.l  d4,d1
.u8_ok:
            move.l  d4,d5
            sub.l   d1,d5               ; s = _ft - EC_MINI(s+1, _ft)
            move.l  d4,d2
            sub.l   d5,d2
            subq.l  #1,d2               ; _ft - (s + 1)
            mulu.l  d3,d2               ; d = ext * (_ft - (s + 1))
            sub.l   d2,32(a0)           ; val -= d
            tst.l   d5
            beq.s   .u8_s0
            move.l  d3,28(a0)           ; rng = ext
            bra.s   .u8_norm
.u8_s0:
            sub.l   d2,28(a0)           ; rng -= d
.u8_norm:
            bsr.w   ec_norm_sub
            move.l  d5,d0
            movem.l (sp)+,d2-d6
            rts

.uint_ft1:
            moveq   #0,d0
            movem.l (sp)+,d2-d6
            rts

.uint_gt8:
            subq.l  #8,d6               ; ftb -= 8
            move.l  d4,d5
            lsr.l   d6,d5
            addq.l  #1,d5               ; ft = (_ft >> ftb) + 1 (<= 256)
            move.l  28(a0),d0           ; rng
            move.l  d5,d1               ; ft
            bsr.w   celt_udiv_sub       ; d0 = ext
            move.l  d0,d3               ; ext
            move.l  32(a0),d1           ; val
            divu.l  d3,d1               ; s = val / ext
            addq.l  #1,d1
            cmp.l   d5,d1
            bls.s   .ug_ok
            move.l  d5,d1
.ug_ok:
            sub.l   d1,d5               ; s = ft - EC_MINI(s+1, ft)
            move.l  d1,d2
            subq.l  #1,d2               ; ft - (s + 1)
            mulu.l  d3,d2               ; d = ext * (ft - (s + 1))
            sub.l   d2,32(a0)           ; val -= d
            tst.l   d5
            beq.s   .ug_s0
            move.l  d3,28(a0)           ; rng = ext
            bra.s   .ug_norm
.ug_s0:
            sub.l   d2,28(a0)           ; rng -= d
.ug_norm:
            bsr.w   ec_norm_sub
            move.l  d6,d2               ; _bits = ftb
            bsr.w   ec_dec_bits_sub     ; d0 = ec_dec_bits(_this, ftb)
            lsl.l   d6,d5
            or.l    d0,d5               ; t = (s << ftb) | bits
            cmp.l   d4,d5               ; if (t <= _ft) return t
            bhi.s   .ug_err
            move.l  d5,d0
            movem.l (sp)+,d2-d6
            rts
.ug_err:
            move.l  #1,44(a0)           ; _this->error = 1
            move.l  d4,d0
            movem.l (sp)+,d2-d6
            rts
            end
