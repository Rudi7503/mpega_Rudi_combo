; opus_fft_ammx.s - Unified 16-bit SoA AMMX kernels for Opus CELT kiss_fft
; vasmm68k_mot -Fhunk -m68080 -opt-speed

            section code,code

            xdef    _opus_fft_pack_soa
            xdef    _opus_fft_unpack_soa
            xdef    _opus_bfly4_soa_ammx
            xdef    _opus_bfly4_m1_soa
            xdef    _opus_bfly3_soa_ammx
            xdef    _opus_bfly5_soa_ammx

; int opus_fft_pack_soa(const int32_t *fout, int16_t *fr, int16_t *fi, uint32_t nfft, uint32_t max_bit)
; Scans OR of |x|, computes dynamic shift sh so highest set bit <= max_bit.
; Packs fout (AoS int32_t) >> sh into fr[], fi[] (SoA int16_t).
; Returns sh in d0 (or -1 if all zeros).
_opus_fft_pack_soa:
            movem.l d2-d5/a2,-(sp)
            ; 5 regs = 20B + 4B ret = 24(sp)
            ; 24=fout, 28=fr, 32=fi, 36=nfft, 40=max_bit
            movea.l 24(sp),a0           ; fout
            move.l  36(sp),d0           ; nfft
            add.l   d0,d0               ; 2 * nfft scalars
            subq.l  #1,d0
            moveq   #0,d4               ; OR mask
.sc_loop:
            move.l  (a0)+,d1
            bpl.s   .sc_pos
            neg.l   d1
.sc_pos:
            or.l    d1,d4
            dbf     d0,.sc_loop

            tst.l   d4
            beq.s   .pk_zero

            bfffo   d4{#0:#32},d1       ; lz
            moveq   #31,d5
            sub.l   d1,d5               ; msb_bit = 31 - lz
            sub.l   40(sp),d5           ; sh = msb_bit - max_bit
            bgt.s   .sh_ok
            moveq   #0,d5
.sh_ok:
            movea.l 24(sp),a0           ; fout
            movea.l 28(sp),a1           ; fr
            movea.l 32(sp),a2           ; fi
            move.l  36(sp),d0           ; nfft
            subq.l  #1,d0
            tst.l   d5
            beq.s   .pk_nosh
.pk_loop:
            move.l  (a0)+,d1
            move.l  (a0)+,d2
            asr.l   d5,d1
            asr.l   d5,d2
            move.w  d1,(a1)+
            move.w  d2,(a2)+
            dbf     d0,.pk_loop
            move.l  d5,d0
            movem.l (sp)+,d2-d5/a2
            rts
.pk_nosh:
            move.l  (a0)+,d1
            move.l  (a0)+,d2
            move.w  d1,(a1)+
            move.w  d2,(a2)+
            dbf     d0,.pk_nosh
            moveq   #0,d0
            movem.l (sp)+,d2-d5/a2
            rts
.pk_zero:
            moveq   #-1,d0
            movem.l (sp)+,d2-d5/a2
            rts

; void opus_fft_unpack_soa(const int16_t *fr, const int16_t *fi, int32_t *fout, uint32_t nfft, uint32_t sh)
_opus_fft_unpack_soa:
            movem.l d2-d3/a2,-(sp)
            ; 12 + 4 = 16(sp)
            ; 16=fr, 20=fi, 24=fout, 28=nfft, 32=sh
            movea.l 16(sp),a0           ; fr
            movea.l 20(sp),a1           ; fi
            movea.l 24(sp),a2           ; fout
            move.l  28(sp),d0           ; nfft
            move.l  32(sp),d3           ; sh
            subq.l  #1,d0
            tst.l   d3
            beq.s   .up_nosh
.up_loop:
            move.w  (a0)+,d1
            ext.l   d1
            lsl.l   d3,d1
            move.w  (a1)+,d2
            ext.l   d2
            lsl.l   d3,d2
            move.l  d1,(a2)+
            move.l  d2,(a2)+
            dbf     d0,.up_loop
            movem.l (sp)+,d2-d3/a2
            rts
.up_nosh:
            move.w  (a0)+,d1
            ext.l   d1
            move.w  (a1)+,d2
            ext.l   d2
            move.l  d1,(a2)+
            move.l  d2,(a2)+
            dbf     d0,.up_nosh
            movem.l (sp)+,d2-d3/a2
            rts

; void opus_bfly4_m1_soa(int16_t *fr, int16_t *fi, uint32_t N)
; Degenerate m==1 butterfly directly in 16-bit SoA (4 points per butterfly = 8 bytes!).
; Uses AMMX vperm/paddw/psubw? Simple scalar 16-bit word ops are already super tight & exact.
_opus_bfly4_m1_soa:
            movem.l d2-d7,-(sp)
            ; 24 + 4 = 28(sp): 28=fr, 32=fi, 36=N
            movea.l 28(sp),a0           ; fr
            movea.l 32(sp),a1           ; fi
            move.l  36(sp),d7           ; N
            subq.l  #1,d7
            blt.s   .m1_done
.m1_loop:
            move.w  (a0),d0             ; f0.r
            move.w  4(a0),d2            ; f2.r
            move.w  d0,d4
            sub.w   d2,d4               ; s0.r = f0.r - f2.r
            add.w   d2,d0               ; f0'.r = f0.r + f2.r

            move.w  (a1),d1             ; f0.i
            move.w  4(a1),d3            ; f2.i
            move.w  d1,d5
            sub.w   d3,d5               ; s0.i = f0.i - f2.i
            add.w   d3,d1               ; f0'.i = f0.i + f2.i

            move.w  2(a0),d2            ; f1.r
            move.w  6(a0),d3            ; f3.r
            move.w  d2,d6
            add.w   d3,d6               ; s1a.r = f1.r + f3.r
            sub.w   d3,d2               ; s1s.r = f1.r - f3.r

            move.w  d0,d3
            sub.w   d6,d3
            move.w  d3,4(a0)            ; F2.r
            add.w   d6,d0
            move.w  d0,(a0)             ; F0.r

            move.w  2(a1),d3            ; f1.i
            move.w  6(a1),d0            ; f3.i
            move.w  d3,d6
            add.w   d0,d6               ; s1a.i = f1.i + f3.i
            sub.w   d0,d3               ; s1s.i = f1.i - f3.i

            move.w  d1,d0
            sub.w   d6,d0
            move.w  d0,4(a1)            ; F2.i
            add.w   d6,d1
            move.w  d1,(a1)             ; F0.i

            ; F1 = (s0.r + s1s.i, s0.i - s1s.r)
            ; F3 = (s0.r - s1s.i, s0.i + s1s.r)
            move.w  d4,d0
            add.w   d3,d0
            move.w  d0,2(a0)
            sub.w   d3,d4
            move.w  d4,6(a0)

            move.w  d5,d0
            sub.w   d2,d0
            move.w  d0,2(a1)
            add.w   d2,d5
            move.w  d5,6(a1)

            addq.l  #8,a0
            addq.l  #8,a1
            dbf     d7,.m1_loop
.m1_done:
            movem.l (sp)+,d2-d7
            rts

; void opus_bfly4_soa_ammx(int16_t *fr, int16_t *fi,
;                          const int16_t *tw_r, const int16_t *tw_i,
;                          uint32_t m, uint32_t N, uint32_t mm, uint32_t tw_stride)
; Processes 4 complex butterflies per iteration directly in SoA 16-bit!
; Note: tw_r / tw_i are pre-packed SoA for this (fstride, m) stage (contiguous, 8-byte aligned!).
; tw_stride == 0 means contiguous tw1_r/tw1_i/tw2_r/tw2_i/tw3_r/tw3_i packed sequentially in tw_r (tw_i unused).
_opus_bfly4_soa_ammx:
            movem.l d2-d7/a2-a6,-(sp)
            ; 11 regs = 44B + 4B ret = 48(sp)
            ; 48=fr, 52=fi, 56=tw_packed(6*m int16_t: tw1r,tw1i,tw2r,tw2i,tw3r,tw3i), 60=m, 64=N, 68=mm
            move.l  60(sp),d5           ; m
            move.l  64(sp),d7           ; N
            subq.l  #1,d7
            blt.w   .ax_done

            move.l  d5,d2
            add.l   d2,d2               ; m1_bytes = m * 2
            move.l  d2,d3
            add.l   d3,d3               ; m2_bytes = 2 * m1
            move.l  d2,d4
            add.l   d3,d4               ; m3_bytes = 3 * m1
            move.l  68(sp),d6
            add.l   d6,d6               ; mm_bytes = mm * 2

            movea.l 48(sp),a0           ; fr_beg
            movea.l 52(sp),a1           ; fi_beg
            move.l  d5,d1
            lsr.l   #2,d1               ; m / 4
            subq.l  #1,d1               ; j_cnt = m/4 - 1

            ; Save loop params on stack:
            ; sp+0=tw_packed, sp+4=fr_cur, sp+8=fi_cur, sp+12=N-1, sp+16=j_cnt
            move.l  d1,-(sp)
            move.l  d7,-(sp)
            move.l  a1,-(sp)
            move.l  a0,-(sp)
            move.l  56+16(sp),-(sp)     ; tw_packed (now at sp+0)

.ax_i_loop:
            movea.l 4(sp),a0            ; fr_cur
            movea.l 8(sp),a1            ; fi_cur
            movea.l 0(sp),a2            ; tw1_r
            lea     (a2,d2.l),a3        ; tw1_i
            lea     (a3,d2.l),a4        ; tw2_r
            lea     (a4,d2.l),a5        ; tw2_i
            lea     (a5,d2.l),a6        ; tw3_r (tw3_i is at (a6,d2.l))
            move.l  16(sp),d0           ; j_cnt
.ax_j_loop:
            ; s0 = F[m] * tw1 -> (e8, e9)
            load    (a0,d2.l),e0
            load    (a1,d2.l),e1
            load    (a2)+,e2
            load    (a3)+,e3
            pmulh   e0,e2,e4
            pmulh   e1,e3,e5
            psubw   e5,e4,e8
            paddw   e8,e8,e8
            pmulh   e0,e3,e4
            pmulh   e1,e2,e5
            paddw   e5,e4,e9
            paddw   e9,e9,e9

            ; s1 = F[m2] * tw2 -> (e10, e11)
            load    (a0,d3.l),e0
            load    (a1,d3.l),e1
            load    (a4)+,e2
            load    (a5)+,e3
            pmulh   e0,e2,e4
            pmulh   e1,e3,e5
            psubw   e5,e4,e10
            paddw   e10,e10,e10
            pmulh   e0,e3,e4
            pmulh   e1,e2,e5
            paddw   e5,e4,e11
            paddw   e11,e11,e11

            ; s2 = F[m3] * tw3 -> (e12, e13)
            load    (a0,d4.l),e0
            load    (a1,d4.l),e1
            load    (a6),e2
            load    (a6,d2.l),e3
            addq.l  #8,a6
            pmulh   e0,e2,e4
            pmulh   e1,e3,e5
            psubw   e5,e4,e12
            paddw   e12,e12,e12
            pmulh   e0,e3,e4
            pmulh   e1,e2,e5
            paddw   e5,e4,e13
            paddw   e13,e13,e13

            ; Combine
            load    (a0),e0
            load    (a1),e1
            paddw   e10,e0,e2
            psubw   e10,e0,e4
            paddw   e11,e1,e3
            psubw   e11,e1,e5

            paddw   e12,e8,e6
            psubw   e12,e8,e14
            paddw   e13,e9,e7
            psubw   e13,e9,e15

            paddw   e6,e2,e0
            store   e0,(a0)
            paddw   e7,e3,e1
            store   e1,(a1)
            psubw   e6,e2,e0
            store   e0,(a0,d3.l)
            psubw   e7,e3,e1
            store   e1,(a1,d3.l)

            paddw   e15,e4,e0
            store   e0,(a0,d2.l)
            psubw   e14,e5,e1
            store   e1,(a1,d2.l)
            psubw   e15,e4,e0
            store   e0,(a0,d4.l)
            paddw   e14,e5,e1
            store   e1,(a1,d4.l)

            addq.l  #8,a0
            addq.l  #8,a1
            dbf     d0,.ax_j_loop

            add.l   d6,4(sp)            ; fr_cur += mm_bytes
            add.l   d6,8(sp)            ; fi_cur += mm_bytes
            subq.l  #1,12(sp)
            bge.w   .ax_i_loop

            adda.w  #20,sp
.ax_done:
            movem.l (sp)+,d2-d7/a2-a6
            rts

; void opus_bfly3_soa_ammx(int16_t *fr, int16_t *fi, const int16_t *tw_packed,
;                          uint32_t m, uint32_t N, uint32_t mm, const int16_t *epi3_q)
; tw_packed = [tw1r, tw1i, tw2r, tw2i], each m int16_t (m1 = 2*m bytes). m multiple of 4.
_opus_bfly3_soa_ammx:
            movem.l d2-d7/a2-a6,-(sp)
            ; 48=fr, 52=fi, 56=tw_packed, 60=m, 64=N, 68=mm, 72=epi3_q
            movea.l 72(sp),a0
            load    (a0),e16            ; epi3_i x4
            load    8(a0),e17           ; -32768 x4 (exact -0.5 for pmulh)

            move.l  60(sp),d5           ; m
            move.l  64(sp),d7           ; N
            subq.l  #1,d7
            blt.w   .b3_done

            move.l  d5,d2
            add.l   d2,d2               ; m1 = 2*m
            move.l  d2,d3
            add.l   d3,d3               ; m2 = 4*m
            move.l  68(sp),d6
            add.l   d6,d6               ; mm_bytes = 2*mm

            move.l  d5,d1
            lsr.l   #2,d1
            subq.l  #1,d1               ; j_cnt = m/4 - 1

            ; sp+0=tw_packed, sp+4=fr_cur, sp+8=fi_cur, sp+12=N-1, sp+16=j_cnt
            move.l  d1,-(sp)
            move.l  d7,-(sp)
            move.l  52+8(sp),-(sp)      ; fi
            move.l  48+12(sp),-(sp)     ; fr
            move.l  56+16(sp),-(sp)     ; tw_packed
.b3_i_loop:
            movea.l 4(sp),a0            ; fr_cur
            movea.l 8(sp),a1            ; fi_cur
            movea.l 0(sp),a2            ; tw1r
            lea     (a2,d2.l),a3        ; tw1i
            lea     (a3,d2.l),a4        ; tw2r
            lea     (a4,d2.l),a5        ; tw2i
            move.l  16(sp),d0           ; j_cnt
.b3_j_loop:
            ; s1 = F[m] * tw1 -> (e8, e9)
            load    (a0,d2.l),e0
            load    (a1,d2.l),e1
            load    (a2)+,e2
            load    (a3)+,e3
            pmulh   e0,e2,e4
            pmulh   e1,e3,e5
            psubw   e5,e4,e8
            paddw   e8,e8,e8
            pmulh   e0,e3,e4
            pmulh   e1,e2,e5
            paddw   e5,e4,e9
            paddw   e9,e9,e9

            ; s2 = F[2*m] * tw2 -> (e10, e11)
            load    (a0,d3.l),e0
            load    (a1,d3.l),e1
            load    (a4)+,e2
            load    (a5)+,e3
            pmulh   e0,e2,e4
            pmulh   e1,e3,e5
            psubw   e5,e4,e10
            paddw   e10,e10,e10
            pmulh   e0,e3,e4
            pmulh   e1,e2,e5
            paddw   e5,e4,e11
            paddw   e11,e11,e11

            paddw   e10,e8,e12          ; s3r = s1r + s2r
            paddw   e11,e9,e13          ; s3i = s1i + s2i
            psubw   e10,e8,e14          ; s0r = s1r - s2r
            psubw   e11,e9,e15          ; s0i = s1i - s2i

            ; er = s0i * epi3_i (>>15), ei = s0r * epi3_i (>>15)
            pmulh   e15,e16,e4
            paddw   e4,e4,e4            ; er
            pmulh   e14,e16,e5
            paddw   e5,e5,e5            ; ei

            ; m2 = F[0] - (s3 >> 1); F[0] += s3
            load    (a0),e0             ; r0
            load    (a1),e1             ; i0
            paddw   e12,e0,e2
            store   e2,(a0)
            paddw   e13,e1,e3
            store   e3,(a1)

            pmulh   e12,e17,e12         ; -(s3r >> 1)
            pmulh   e13,e17,e13         ; -(s3i >> 1)
            paddw   e12,e0,e0           ; m2r = r0 - (s3r >> 1)
            paddw   e13,e1,e1           ; m2i = i0 - (s3i >> 1)

            ; F[m]   = (m2r - er, m2i + ei)
            ; F[2*m] = (m2r + er, m2i - ei)
            psubw   e4,e0,e2
            store   e2,(a0,d2.l)
            paddw   e5,e1,e3
            store   e3,(a1,d2.l)
            paddw   e4,e0,e2
            store   e2,(a0,d3.l)
            psubw   e5,e1,e3
            store   e3,(a1,d3.l)

            addq.l  #8,a0
            addq.l  #8,a1
            dbf     d0,.b3_j_loop

            add.l   d6,4(sp)
            add.l   d6,8(sp)
            subq.l  #1,12(sp)
            bge.w   .b3_i_loop
            adda.w  #20,sp
.b3_done:
            movem.l (sp)+,d2-d7/a2-a6
            rts

; void opus_bfly5_soa_ammx(int16_t *fr, int16_t *fi, const int16_t *tw_packed,
;                          uint32_t m, uint32_t N, uint32_t mm, const int16_t *y_consts)
; tw_packed = [tw1r, tw1i, tw2r, tw2i, tw3r, tw3i, tw4r, tw4i], each m int16_t. m multiple of 4.
; y_consts  = 4 qwords: [ya.r*4, ya.i*4, yb.r*4, yb.i*4].
_opus_bfly5_soa_ammx:
            movem.l d2-d7/a2-a6,-(sp)
            ; 48=fr, 52=fi, 56=tw_packed, 60=m, 64=N, 68=mm, 72=y_consts
            movea.l 72(sp),a0
            load    (a0)+,e16           ; ya.r x4
            load    (a0)+,e17           ; ya.i x4
            load    (a0)+,e18           ; yb.r x4
            load    (a0),e19            ; yb.i x4

            move.l  60(sp),d5           ; m
            move.l  64(sp),d7           ; N
            subq.l  #1,d7
            blt.w   .b5_done

            move.l  d5,d2
            add.l   d2,d2               ; m1 = 2*m
            move.l  d2,d3
            add.l   d3,d3               ; m2 = 4*m
            move.l  d2,d4
            add.l   d3,d4               ; m3 = 6*m
            move.l  d3,d6
            add.l   d6,d6               ; m4 = 8*m (save mm separately)

            move.l  d5,d1
            lsr.l   #2,d1
            subq.l  #1,d1               ; j_cnt = m/4 - 1

            ; sp+0=tw_packed, sp+4=fr_cur, sp+8=fi_cur, sp+12=N-1, sp+16=j_cnt, sp+20=mm_bytes, sp+24=m4
            move.l  d6,-(sp)            ; m4
            move.l  68+4(sp),d0
            add.l   d0,d0
            move.l  d0,-(sp)            ; mm_bytes
            move.l  d1,-(sp)            ; j_cnt
            move.l  d7,-(sp)            ; N-1
            move.l  52+16(sp),-(sp)     ; fi
            move.l  48+20(sp),-(sp)     ; fr
            move.l  56+24(sp),-(sp)     ; tw_packed
.b5_i_loop:
            movea.l 4(sp),a0            ; fr_cur
            movea.l 8(sp),a1            ; fi_cur
            movea.l 0(sp),a2            ; tw1r
            lea     (a2,d3.l),a3        ; tw2r
            lea     (a3,d3.l),a4        ; tw3r
            lea     (a4,d3.l),a5        ; tw4r
            move.l  16(sp),d0           ; j_cnt
            move.l  24(sp),d6           ; m4
.b5_j_loop:
            ; s1 = F[m] * tw1 -> (e8, e9)
            load    (a0,d2.l),e0
            load    (a1,d2.l),e1
            load    (a2),e2
            load    (a2,d2.l),e3
            addq.l  #8,a2
            pmulh   e0,e2,e4
            pmulh   e1,e3,e5
            psubw   e5,e4,e8
            paddw   e8,e8,e8
            pmulh   e0,e3,e4
            pmulh   e1,e2,e5
            paddw   e5,e4,e9
            paddw   e9,e9,e9

            ; s4 = F[4*m] * tw4 -> (e10, e11)
            load    (a0,d6.l),e0
            load    (a1,d6.l),e1
            load    (a5),e2
            load    (a5,d2.l),e3
            addq.l  #8,a5
            pmulh   e0,e2,e4
            pmulh   e1,e3,e5
            psubw   e5,e4,e10
            paddw   e10,e10,e10
            pmulh   e0,e3,e4
            pmulh   e1,e2,e5
            paddw   e5,e4,e11
            paddw   e11,e11,e11

            ; s7 = s1 + s4 (e20, e21), s10 = s1 - s4 (e22, e23)
            paddw   e10,e8,e20          ; s7r
            paddw   e11,e9,e21          ; s7i
            psubw   e10,e8,e22          ; s10r
            psubw   e11,e9,e23          ; s10i

            ; s2 = F[2*m] * tw2 -> (e8, e9)
            load    (a0,d3.l),e0
            load    (a1,d3.l),e1
            load    (a3),e2
            load    (a3,d2.l),e3
            addq.l  #8,a3
            pmulh   e0,e2,e4
            pmulh   e1,e3,e5
            psubw   e5,e4,e8
            paddw   e8,e8,e8
            pmulh   e0,e3,e4
            pmulh   e1,e2,e5
            paddw   e5,e4,e9
            paddw   e9,e9,e9

            ; s3 = F[3*m] * tw3 -> (e10, e11)
            load    (a0,d4.l),e0
            load    (a1,d4.l),e1
            load    (a4),e2
            load    (a4,d2.l),e3
            addq.l  #8,a4
            pmulh   e0,e2,e4
            pmulh   e1,e3,e5
            psubw   e5,e4,e10
            paddw   e10,e10,e10
            pmulh   e0,e3,e4
            pmulh   e1,e2,e5
            paddw   e5,e4,e11
            paddw   e11,e11,e11

            ; s8 = s2 + s3 (e12, e13), s9 = s2 - s3 (e14, e15)
            paddw   e10,e8,e12          ; s8r
            paddw   e11,e9,e13          ; s8i
            psubw   e10,e8,e14          ; s9r
            psubw   e11,e9,e15          ; s9i

            ; Load s0 = F[0]; store F[0] = s0 + s7 + s8
            load    (a0),e0             ; s0r
            load    (a1),e1             ; s0i
            paddw   e20,e12,e2
            paddw   e0,e2,e2
            store   e2,(a0)
            paddw   e21,e13,e3
            paddw   e1,e3,e3
            store   e3,(a1)

            ; s5r = s0r + s7r*ya.r + s8r*yb.r -> e2
            pmulh   e20,e16,e4
            paddw   e4,e4,e4
            pmulh   e12,e18,e5
            paddw   e5,e5,e5
            paddw   e5,e4,e4
            paddw   e0,e4,e2            ; s5r

            ; s5i = s0i + s7i*ya.r + s8i*yb.r -> e3
            pmulh   e21,e16,e4
            paddw   e4,e4,e4
            pmulh   e13,e18,e5
            paddw   e5,e5,e5
            paddw   e5,e4,e4
            paddw   e1,e4,e3            ; s5i

            ; s6r =  s10i*ya.i + s9i*yb.i -> e6
            pmulh   e23,e17,e4
            paddw   e4,e4,e4
            pmulh   e15,e19,e5
            paddw   e5,e5,e5
            paddw   e5,e4,e6            ; s6r

            ; s6i = -s10r*ya.i - s9r*yb.i -> e7
            pmulh   e22,e17,e4
            paddw   e4,e4,e4
            pmulh   e14,e19,e5
            paddw   e5,e5,e5
            paddw   e5,e4,e7            ; -s6i (so s5i - s6i = s5i + e7, s5i + s6i = s5i - e7!)

            ; F[m] = (s5r - s6r, s5i + (-s6i)), F[4*m] = (s5r + s6r, s5i - (-s6i))
            psubw   e6,e2,e4
            store   e4,(a0,d2.l)
            paddw   e7,e3,e5
            store   e5,(a1,d2.l)
            paddw   e6,e2,e4
            store   e4,(a0,d6.l)
            psubw   e7,e3,e5
            store   e5,(a1,d6.l)

            ; s11r = s0r + s7r*yb.r + s8r*ya.r -> e2
            pmulh   e20,e18,e4
            paddw   e4,e4,e4
            pmulh   e12,e16,e5
            paddw   e5,e5,e5
            paddw   e5,e4,e4
            paddw   e0,e4,e2            ; s11r

            ; s11i = s0i + s7i*yb.r + s8i*ya.r -> e3
            pmulh   e21,e18,e4
            paddw   e4,e4,e4
            pmulh   e13,e16,e5
            paddw   e5,e5,e5
            paddw   e5,e4,e4
            paddw   e1,e4,e3            ; s11i

            ; s12r = -s10i*yb.i + s9i*ya.i -> e6
            pmulh   e15,e17,e4
            paddw   e4,e4,e4
            pmulh   e23,e19,e5
            paddw   e5,e5,e5
            psubw   e5,e4,e6            ; s12r

            ; s12i =  s10r*yb.i - s9r*ya.i -> e7
            pmulh   e22,e19,e4
            paddw   e4,e4,e4
            pmulh   e14,e17,e5
            paddw   e5,e5,e5
            psubw   e5,e4,e7            ; s12i

            ; F[2*m] = (s11r + s12r, s11i + s12i), F[3*m] = (s11r - s12r, s11i - s12i)
            paddw   e6,e2,e4
            store   e4,(a0,d3.l)
            paddw   e7,e3,e5
            store   e5,(a1,d3.l)
            psubw   e6,e2,e4
            store   e4,(a0,d4.l)
            psubw   e7,e3,e5
            store   e5,(a1,d4.l)

            addq.l  #8,a0
            addq.l  #8,a1
            dbf     d0,.b5_j_loop

            move.l  20(sp),d0           ; mm_bytes
            add.l   d0,4(sp)
            add.l   d0,8(sp)
            subq.l  #1,12(sp)
            bge.w   .b5_i_loop
            adda.w  #28,sp
.b5_done:
            movem.l (sp)+,d2-d7/a2-a6
            rts
            end
