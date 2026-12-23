; opus_dsp_mac.s
; Apollo 68080 EMAC DSP routines for libopus CELT (kiss_fft & mdct)
; vasmm68k_mot -Fhunk -m68080 -opt-speed

            section code,code

            xdef    _opus_kf_bfly4_mac
            xdef    _opus_mdct_prerot_mac
            xdef    _opus_mdct_postrot_mac
            xdef    _opus_mdct_tdac_mac
            xdef    _opus_comb_filter_const_mac
            xdef    _opus_deemphasis_stereo_mac
            xdef    _opus_kf_bfly2_mac
            xdef    _opus_kf_bfly3_mac
            xdef    _opus_kf_bfly5_mac

; void opus_kf_bfly4_mac(int32_t *Fout, uint32_t fstride, const int16_t *twiddles,
;                        uint32_t m, uint32_t N, uint32_t mm);
_opus_kf_bfly4_mac:
            movem.l d2-d7/a2-a6,-(sp)
            ; 11 regs = 44B + 4B ret = 48(sp)
            ; 48=Fout, 52=fstride, 56=twiddles, 60=m, 64=N, 68=mm
            movea.l 48(sp),a0           ; Fout
            move.l  60(sp),d0           ; m
            move.l  64(sp),d7           ; N
            subq.l  #1,d7
            blt.w   .b4_done

            cmpi.l  #1,d0
            bne.s   .b4_m_gt1

            ; --- m == 1: pure add/sub ---
.b4_m1_loop:
            move.l  (a0),d0             ; F0.r
            move.l  4(a0),d1            ; F0.i
            move.l  16(a0),d2           ; F2.r
            move.l  20(a0),d3           ; F2.i
            move.l  d0,d4
            sub.l   d2,d4               ; s0.r = F0.r - F2.r
            add.l   d2,d0               ; F0'.r = F0.r + F2.r
            move.l  d1,d5
            sub.l   d3,d5               ; s0.i = F0.i - F2.i
            add.l   d3,d1               ; F0'.i = F0.i + F2.i

            move.l  8(a0),d2            ; F1.r
            move.l  12(a0),d3           ; F1.i
            move.l  24(a0),d6           ; F3.r
            movea.l 28(a0),a1           ; F3.i

            movea.l d2,a2               ; save F1.r
            add.l   d6,d2               ; s1_add.r = F1.r + F3.r
            move.l  a1,d6               ; F3.i
            add.l   d3,d6               ; s1_add.i = F1.i + F3.i

            ; F2 = F0' - s1_add, F0 = F0' + s1_add
            move.l  d0,a3
            sub.l   d2,d0
            move.l  d0,16(a0)
            move.l  a3,d0
            add.l   d2,d0
            move.l  d0,(a0)

            move.l  d1,a3
            sub.l   d6,d1
            move.l  d1,20(a0)
            move.l  a3,d1
            add.l   d6,d1
            move.l  d1,4(a0)

            ; s1_sub = F1 - F3
            move.l  a2,d2               ; F1.r
            sub.l   24(a0),d2           ; s1_sub.r = F1.r - F3.r
            sub.l   a1,d3               ; s1_sub.i = F1.i - F3.i

            ; F1 = (s0.r + s1_sub.i, s0.i - s1_sub.r)
            ; F3 = (s0.r - s1_sub.i, s0.i + s1_sub.r)
            move.l  d4,d0
            add.l   d3,d0
            move.l  d0,8(a0)
            sub.l   d3,d4
            move.l  d4,24(a0)

            move.l  d5,d1
            sub.l   d2,d1
            move.l  d1,12(a0)
            add.l   d2,d5
            move.l  d5,28(a0)

            lea     32(a0),a0
            dbra.l  d7,.b4_m1_loop
            bra.w   .b4_done

.b4_m_gt1:
            suba.w  #36,sp
            ; 0(sp)=Fout_beg, 4(sp)=i, 8(sp)=N_m1, 12(sp)=mm_bytes
            ; 16(sp)=fs1_bytes, 20(sp)=fs2_bytes, 24(sp)=fs3_bytes, 28(sp)=j_rem, 32(sp)=s0_r
            ; args at 48+36 = 84(sp): 84=Fout, 88=fstride, 92=tw, 96=m, 100=N, 104=mm
            move.l  84(sp),0(sp)        ; Fout_beg
            clr.l   4(sp)               ; i = 0
            move.l  d7,8(sp)            ; N - 1
            move.l  104(sp),d1
            lsl.l   #3,d1
            move.l  d1,12(sp)           ; mm * 8

            move.l  88(sp),d1           ; fstride
            lsl.l   #2,d1               ; fstride * 4 bytes (kiss_twiddle_cpx = 4B)
            move.l  d1,16(sp)           ; fs1
            add.l   d1,d1
            move.l  d1,20(sp)           ; fs2
            add.l   16(sp),d1
            move.l  d1,24(sp)           ; fs3

            move.l  96(sp),d6           ; m
            lsl.l   #3,d6               ; d6 = m * 8 bytes (m1_bytes)
            move.l  d6,d7
            add.l   d7,d7               ; d7 = m2_bytes
            move.l  d6,d5
            add.l   d7,d5               ; d5 = m3_bytes

            dc.w    $4E7A,$081C         ; clear ACC0
            dc.w    $4E7A,$081D         ; clear ACC1

.b4_i_loop:
            move.l  4(sp),d0            ; i
            mulu.l  12(sp),d0           ; i * mm * 8
            movea.l 0(sp),a0
            adda.l  d0,a0               ; Fout = Fout_beg + i*mm

            movea.l 92(sp),a1           ; tw1
            movea.l a1,a2               ; tw2
            movea.l a1,a3               ; tw3
            move.l  96(sp),d0
            subq.l  #1,d0
            move.l  d0,28(sp)           ; j_rem = m - 1

.b4_j_loop:
            ; scratch[0] = Fout[m] * *tw1 -> (a4, a5) = (r, i)
            move.l  (a0,d6.l),d0        ; F[m].r
            move.l  4(a0,d6.l),d1       ; F[m].i
            move.w  (a1),d2
            swap    d2
            clr.w   d2                  ; tw1.r << 16
            move.w  2(a1),d3
            swap    d3
            clr.w   d3                  ; tw1.i << 16
            adda.l  16(sp),a1
            dc.w    $4C00,$2024         ; maac d0,d2,acc0 (a.r * b.r)
            dc.w    $4C01,$3C24         ; msac d1,d3,acc0 (-a.i * b.i)
            dc.w    $4C00,$3035         ; maac d0,d3,acc1 (a.r * b.i)
            dc.w    $4C01,$2035         ; maac d1,d2,acc1 (a.i * b.r)
            dc.w    $4E7A,$081C         ; d0 = s0.r
            dc.w    $4E7A,$181D         ; d1 = s0.i
            movea.l d0,a4               ; s0.r
            movea.l d1,a5               ; s0.i

            ; scratch[1] = Fout[m2] * *tw2 -> (d4, a6) = (s1.r, s1.i)
            move.l  (a0,d7.l),d0
            move.l  4(a0,d7.l),d1
            move.w  (a2),d2
            swap    d2
            clr.w   d2
            move.w  2(a2),d3
            swap    d3
            clr.w   d3
            adda.l  20(sp),a2
            dc.w    $4C00,$2024
            dc.w    $4C01,$3C24
            dc.w    $4C00,$3035
            dc.w    $4C01,$2035
            dc.w    $4E7A,$081C
            dc.w    $4E7A,$181D
            move.l  d0,d4               ; s1.r
            movea.l d1,a6               ; s1.i

            ; scratch[2] = Fout[m3] * *tw3 -> (d0, d1) = (s2.r, s2.i)
            move.l  (a0,d5.l),d0
            move.l  4(a0,d5.l),d1
            move.w  (a3),d2
            swap    d2
            clr.w   d2
            move.w  2(a3),d3
            swap    d3
            clr.w   d3
            adda.l  24(sp),a3
            dc.w    $4C00,$2024
            dc.w    $4C01,$3C24
            dc.w    $4C00,$3035
            dc.w    $4C01,$2035
            dc.w    $4E7A,$081C         ; s2.r
            dc.w    $4E7A,$181D         ; s2.i

            ; s5 = *Fout - s1, *Fout += s1
            move.l  (a0),d2             ; F0.r
            move.l  d2,d3
            sub.l   d4,d3               ; s5.r = F0.r - s1.r
            move.l  d3,32(sp)           ; save s5.r
            add.l   d4,d2               ; F0'.r = F0.r + s1.r

            move.l  4(a0),d3            ; F0.i
            move.l  d3,d4
            sub.l   a6,d4               ; d4 = s5.i = F0.i - s1.i
            add.l   a6,d3               ; d3 = F0'.i = F0.i + s1.i

            ; s3 = s0 + s2, s4 = s0 - s2 (a4/a5 +/- d0/d1)
            move.l  a4,a6
            sub.l   d0,a6               ; a6 = s4.r = s0.r - s2.r
            add.l   d0,a4               ; a4 = s3.r = s0.r + s2.r

            move.l  a5,d0
            sub.l   d1,d0               ; d0 = s4.i = s0.i - s2.i
            add.l   d1,a5               ; a5 = s3.i = s0.i + s2.i

            ; Fout[m2] = F0' - s3, Fout[0] = F0' + s3
            move.l  d2,d1
            sub.l   a4,d1
            move.l  d1,(a0,d7.l)        ; F[m2].r
            add.l   a4,d2
            move.l  d2,(a0)             ; F[0].r

            move.l  d3,d1
            sub.l   a5,d1
            move.l  d1,4(a0,d7.l)       ; F[m2].i
            add.l   a5,d3
            move.l  d3,4(a0)            ; F[0].i

            ; Fout[m]  = (s5.r + s4.i, s5.i - s4.r)
            ; Fout[m3] = (s5.r - s4.i, s5.i + s4.r)
            move.l  32(sp),d2           ; s5.r
            move.l  d2,d3
            add.l   d0,d2
            move.l  d2,(a0,d6.l)        ; F[m].r
            sub.l   d0,d3
            move.l  d3,(a0,d5.l)        ; F[m3].r

            move.l  d4,d2               ; s5.i
            move.l  d2,d3
            sub.l   a6,d2
            move.l  d2,4(a0,d6.l)       ; F[m].i
            add.l   a6,d3
            move.l  d3,4(a0,d5.l)       ; F[m3].i

            addq.l  #8,a0               ; ++Fout
            subq.l  #1,28(sp)
            bge.w   .b4_j_loop

            addq.l  #1,4(sp)
            subq.l  #1,8(sp)
            bge.w   .b4_i_loop

            adda.w  #36,sp
.b4_done:
            movem.l (sp)+,d2-d7/a2-a6
            rts

; void opus_mdct_prerot_mac(const int32_t *in, int32_t *yp, const int16_t *trig,
;                           const int16_t *bitrev, uint32_t N4, uint32_t stride);
_opus_mdct_prerot_mac:
            movem.l d2-d7/a2-a5,-(sp)
            ; 10 regs = 40B + 4B ret = 44(sp)
            ; 44=in, 48=yp, 52=trig, 56=bitrev, 60=N4, 64=stride
            movea.l 44(sp),a0           ; xp1 = in
            move.l  60(sp),d7           ; N4
            move.l  64(sp),d6           ; stride
            move.l  d7,d0
            add.l   d0,d0               ; N2 = 2*N4
            subq.l  #1,d0               ; N2 - 1
            mulu.l  d6,d0
            lsl.l   #2,d0
            lea     (a0,d0.l),a1        ; xp2 = in + stride*(N2 - 1)
            lsl.l   #3,d6               ; d6 = 2 * stride * 4 bytes

            movea.l 48(sp),a2           ; yp
            movea.l 52(sp),a3           ; t0 = &trig[0]
            move.l  d7,d0
            add.l   d0,d0
            lea     (a3,d0.l),a4        ; t1 = &trig[N4]
            movea.l 56(sp),a5           ; bitrev

            subq.l  #1,d7
            blt.s   .pre_done
            dc.w    $4E7A,$081C         ; clear ACC0
            dc.w    $4E7A,$081D         ; clear ACC1

.pre_loop:
            move.l  (a0),d0             ; *xp1
            adda.l  d6,a0
            move.l  (a1),d1             ; *xp2
            suba.l  d6,a1
            move.w  (a3)+,d2
            swap    d2
            clr.w   d2                  ; t0 << 16
            move.w  (a4)+,d3
            swap    d3
            clr.w   d3                  ; t1 << 16

            ; yr = xp2*t0 + xp1*t1 -> ACC0
            ; yi = xp1*t0 - xp2*t1 -> ACC1
            dc.w    $4C01,$2024         ; maac d1,d2,acc0
            dc.w    $4C00,$3024         ; maac d0,d3,acc0
            dc.w    $4C00,$2035         ; maac d0,d2,acc1
            dc.w    $4C01,$3C35         ; msac d1,d3,acc1
            move.w  (a5)+,d4
            ext.l   d4
            lsl.l   #3,d4               ; 2*rev*4 = rev*8
            dc.w    $4E7A,$081C         ; d0 = yr
            dc.w    $4E7A,$181D         ; d1 = yi
            move.l  d1,0(a2,d4.l)       ; yp[2*rev] = yi
            move.l  d0,4(a2,d4.l)       ; yp[2*rev+1] = yr
            dbra.l  d7,.pre_loop
.pre_done:
            movem.l (sp)+,d2-d7/a2-a5
            rts

; void opus_mdct_postrot_mac(int32_t *yp0, int32_t *yp1, const int16_t *trig,
;                            uint32_t N4, uint32_t count);
_opus_mdct_postrot_mac:
            movem.l d2-d7/a2-a5,-(sp)
            ; 44=yp0, 48=yp1, 52=trig, 56=N4, 60=count ((N4+1)>>1)
            movea.l 44(sp),a0           ; yp0
            movea.l 48(sp),a1           ; yp1
            movea.l 52(sp),a2           ; t_i = &trig[0]
            move.l  56(sp),d0           ; N4
            add.l   d0,d0               ; N4 * 2 bytes
            lea     (a2,d0.l),a3        ; t_N4_i = &trig[N4]
            movea.l a3,a4               ; t_N4_m = &trig[N4] (walks backward)
            lea     (a3,d0.l),a5        ; t_N2_m = &trig[N2] (walks backward)
            move.l  60(sp),d7
            subq.l  #1,d7
            blt.s   .post_done

            dc.w    $4E7A,$081C
            dc.w    $4E7A,$081D
.post_loop:
            move.l  4(a0),d0            ; re0 = yp0[1]
            move.l  (a0),d1             ; im0 = yp0[0]
            move.w  (a2)+,d2
            swap    d2
            clr.w   d2                  ; t0 << 16
            move.w  (a3)+,d3
            swap    d3
            clr.w   d3                  ; t1 << 16
            dc.w    $4C00,$2024         ; maac d0,d2,acc0 (re0*t0)
            dc.w    $4C01,$3024         ; maac d1,d3,acc0 (im0*t1)
            dc.w    $4C00,$3035         ; maac d0,d3,acc1 (re0*t1)
            dc.w    $4C01,$2C35         ; msac d1,d2,acc1 (-im0*t0)

            move.l  4(a1),d4            ; re1 = yp1[1]
            move.l  (a1),d5             ; im1 = yp1[0]
            dc.w    $4E7A,$081C         ; d0 = yr0
            dc.w    $4E7A,$181D         ; d1 = yi0
            move.l  d0,(a0)             ; yp0[0] = yr0
            move.l  d1,4(a1)            ; yp1[1] = yi0

            move.w  -(a4),d2
            swap    d2
            clr.w   d2
            move.w  -(a5),d3
            swap    d3
            clr.w   d3
            dc.w    $4C04,$2024         ; maac d4,d2,acc0
            dc.w    $4C05,$3024         ; maac d5,d3,acc0
            dc.w    $4C04,$3035         ; maac d4,d3,acc1
            dc.w    $4C05,$2C35         ; msac d5,d2,acc1
            dc.w    $4E7A,$081C         ; d0 = yr1
            dc.w    $4E7A,$181D         ; d1 = yi1
            move.l  d0,(a1)             ; yp1[0] = yr1
            move.l  d1,4(a0)            ; yp0[1] = yi1

            addq.l  #8,a0
            subq.l  #8,a1
            dbra.l  d7,.post_loop
.post_done:
            movem.l (sp)+,d2-d7/a2-a5
            rts

; void opus_mdct_tdac_mac(int32_t *out, const int16_t *window, uint32_t overlap);
_opus_mdct_tdac_mac:
            movem.l d2-d7/a2-a3,-(sp)
            ; 8 regs = 32B + 4B ret = 36(sp)
            movea.l 36(sp),a0           ; yp1 = out
            move.l  44(sp),d7           ; overlap
            move.l  d7,d0
            lsl.l   #2,d0
            lea     (a0,d0.l),a1        ; xp1_end = out + overlap
            movea.l 40(sp),a2           ; wp1 = window
            move.l  d7,d0
            add.l   d0,d0
            lea     (a2,d0.l),a3        ; wp2_end = window + overlap
            lsr.l   #1,d7               ; overlap / 2
            subq.l  #1,d7
            blt.s   .td_done

            dc.w    $4E7A,$081C
            dc.w    $4E7A,$081D
.td_loop:
            move.l  -(a1),d0            ; x1 = *--xp1
            move.l  (a0),d1             ; x2 = *yp1
            move.w  (a2)+,d2
            swap    d2
            clr.w   d2                  ; w1 << 16
            move.w  -(a3),d3
            swap    d3
            clr.w   d3                  ; w2 << 16

            ; *yp1++ = w2*x2 - w1*x1 -> ACC0
            ; *xp1   = w1*x2 + w2*x1 -> ACC1
            dc.w    $4C01,$3024         ; maac d1,d3,acc0
            dc.w    $4C00,$2C24         ; msac d0,d2,acc0
            dc.w    $4C01,$2035         ; maac d1,d2,acc1
            dc.w    $4C00,$3035         ; maac d0,d3,acc1
            dc.w    $4E7A,$081C
            dc.w    $4E7A,$181D
            move.l  d0,(a0)+
            move.l  d1,(a1)
            dbra.l  d7,.td_loop
.td_done:
            movem.l (sp)+,d2-d7/a2-a3
            rts

; void opus_comb_filter_const_mac(int32_t *y, int32_t *x, int32_t T, int32_t N,
;                                 int32_t g10, int32_t g11, int32_t g12);
_opus_comb_filter_const_mac:
            movem.l d2-d7/a2-a6,-(sp)
            ; 11 regs = 44B + 4B ret = 48(sp)
            ; 48=y, 52=x, 56=T, 60=N, 64=g10, 68=g11, 72=g12
            movea.l 48(sp),a0           ; y
            movea.l 52(sp),a2           ; x
            move.l  56(sp),d0           ; T
            neg.l   d0
            lsl.l   #2,d0
            lea     (a2,d0.l),a1        ; &x[-T]

            movea.l -8(a1),a6           ; x4 = x[-T-2]
            movea.l -4(a1),a5           ; x3 = x[-T-1]
            movea.l (a1),a4             ; x2 = x[-T]
            movea.l 4(a1),a3            ; x1 = x[-T+1]
            addq.l  #8,a1               ; a1 = &x[-T+2]

            move.l  64(sp),d4
            swap    d4
            clr.w   d4                  ; g10 << 16
            move.l  68(sp),d5
            swap    d5
            clr.w   d5                  ; g11 << 16
            move.l  72(sp),d6
            swap    d6
            clr.w   d6                  ; g12 << 16

            move.l  60(sp),d7           ; N
            dc.w    $4E7A,$081C         ; clear ACC0
            dc.w    $4E7A,$081D         ; clear ACC1

            move.l  d7,d2
            lsr.l   #1,d2               ; N / 2
            subq.l  #1,d2
            blt.s   .comb_tail

.comb_loop2:
            ; --- Sample 0 -> ACC0 ---
            move.l  (a1)+,d0            ; x0_a = x[i-T+2]
            move.l  a4,d1               ; x2
            dc.w    $4C01,$4024         ; maac d1,d4,acc0
            move.l  a3,d1               ; x1
            add.l   a5,d1               ; x1 + x3
            dc.w    $4C01,$5024         ; maac d1,d5,acc0
            move.l  d0,d1               ; x0_a
            add.l   a6,d1               ; x0_a + x4
            dc.w    $4C01,$6024         ; maac d1,d6,acc0

            ; --- Sample 1 -> ACC1 (a4=x1, a3+a4_old=x0_a+x2, x0_b+x3) ---
            move.l  (a1)+,d3            ; x0_b = x[i+1-T+2]
            move.l  a3,d1               ; new x2 = old x1 (a3)
            dc.w    $4C01,$4035         ; maac d1,d4,acc1
            move.l  d0,d1               ; new x1 = x0_a
            add.l   a4,d1               ; x0_a + old x2 (a4)
            dc.w    $4C01,$5035         ; maac d1,d5,acc1
            move.l  d3,d1               ; x0_b
            add.l   a5,d1               ; x0_b + old x3 (a5)
            dc.w    $4C01,$6035         ; maac d1,d6,acc1

            ; Advance window by 2: x4=x2(a4), x3=x1(a3), x2=x0_a(d0), x1=x0_b(d3)
            movea.l a4,a6
            movea.l a3,a5
            movea.l d0,a4
            movea.l d3,a3

            dc.w    $4E7A,$081C         ; d0 = acc0
            add.l   (a2)+,d0
            cmpi.l  #300000000,d0
            ble.s   .c2_nh0
            move.l  #300000000,d0
            bra.s   .c2_st0
.c2_nh0:
            cmpi.l  #-300000000,d0
            bge.s   .c2_st0
            move.l  #-300000000,d0
.c2_st0:
            move.l  d0,(a0)+

            dc.w    $4E7A,$081D         ; d0 = acc1
            add.l   (a2)+,d0
            cmpi.l  #300000000,d0
            ble.s   .c2_nh1
            move.l  #300000000,d0
            bra.s   .c2_st1
.c2_nh1:
            cmpi.l  #-300000000,d0
            bge.s   .c2_st1
            move.l  #-300000000,d0
.c2_st1:
            move.l  d0,(a0)+
            dbra.l  d2,.comb_loop2

.comb_tail:
            andi.l  #1,d7
            beq.s   .comb_done
            move.l  (a1)+,d0
            move.l  a4,d1
            dc.w    $4C01,$4024
            move.l  a3,d1
            add.l   a5,d1
            dc.w    $4C01,$5024
            move.l  d0,d1
            add.l   a6,d1
            dc.w    $4C01,$6024
            dc.w    $4E7A,$081C
            add.l   (a2)+,d0
            cmpi.l  #300000000,d0
            ble.s   .comb_no_hi
            move.l  #300000000,d0
            bra.s   .comb_store
.comb_no_hi:
            cmpi.l  #-300000000,d0
            bge.s   .comb_store
            move.l  #-300000000,d0
.comb_store:
            move.l  d0,(a0)+
            bra.s   .comb_done

.comb_done:
            movem.l (sp)+,d2-d7/a2-a6
            rts

; void opus_deemphasis_stereo_mac(int32_t *in0, int32_t *in1, int16_t *pcm,
;                                 int32_t N, int32_t coef0, int32_t *mem);
_opus_deemphasis_stereo_mac:
            movem.l d2-d7/a2-a3,-(sp)
            ; 8 regs = 32B + 4B ret = 36(sp)
            ; 36=in0, 40=in1, 44=pcm, 48=N, 52=coef0, 56=mem
            movea.l 36(sp),a0           ; x0
            movea.l 40(sp),a1           ; x1
            movea.l 44(sp),a2           ; pcm
            movea.l 56(sp),a3           ; mem
            move.l  (a3),d3             ; m0 = mem[0]
            move.l  4(a3),d4            ; m1 = mem[1]
            move.l  52(sp),d6
            swap    d6
            clr.w   d6                  ; coef0 << 16
            move.l  #2048,d5            ; rounding constant
            moveq   #12,d2              ; SIG_SHIFT = 12
            move.l  48(sp),d7           ; N
            subq.l  #1,d7
            blt.s   .deemph_done
            dc.w    $4E7A,$081C         ; clear ACC0
            dc.w    $4E7A,$081D         ; clear ACC1

.deemph_loop:
            move.l  (a0)+,d0
            add.l   d3,d0               ; tmp0 = x0[j] + m0
            dc.w    $4C00,$6024         ; maac d0,d6,acc0 (m0_next)
            move.l  (a1)+,d1
            add.l   d4,d1               ; tmp1 = x1[j] + m1
            dc.w    $4C01,$6035         ; maac d1,d6,acc1 (m1_next)

            add.l   d5,d0
            asr.l   d2,d0
            cmpi.l  #32767,d0
            ble.s   .de_no_hi0
            move.w  #32767,d0
            bra.s   .de_w0
.de_no_hi0:
            cmpi.l  #-32768,d0
            bge.s   .de_w0
            move.w  #-32768,d0
.de_w0:
            move.w  d0,(a2)+

            add.l   d5,d1
            asr.l   d2,d1
            cmpi.l  #32767,d1
            ble.s   .de_no_hi1
            move.w  #32767,d1
            bra.s   .de_w1
.de_no_hi1:
            cmpi.l  #-32768,d1
            bge.s   .de_w1
            move.w  #-32768,d1
.de_w1:
            move.w  d1,(a2)+

            dc.w    $4E7A,$381C         ; d3 = m0
            dc.w    $4E7A,$481D         ; d4 = m1
            dbra.l  d7,.deemph_loop

.deemph_done:
            move.l  d3,(a3)
            move.l  d4,4(a3)
            movem.l (sp)+,d2-d7/a2-a3
            rts

; void opus_kf_bfly2_mac(int32_t *Fout, uint32_t N); (m == 4)
_opus_kf_bfly2_mac:
            movem.l d2-d7,-(sp)
            ; 6 regs = 24B + 4B ret = 28(sp)
            movea.l 28(sp),a0           ; Fout
            move.l  32(sp),d7           ; N
            subq.l  #1,d7
            blt.s   .b2_done
            move.l  #$5A820000,d6       ; tw = 23170 << 16
            dc.w    $4E7A,$081C         ; clear ACC0
            dc.w    $4E7A,$081D         ; clear ACC1

.b2_loop:
            ; [0]: Fout[0], Fout[4] (offset 0, 32)
            move.l  32(a0),d0           ; t.r
            move.l  36(a0),d1           ; t.i
            move.l  (a0),d2
            move.l  d2,d3
            sub.l   d0,d2
            move.l  d2,32(a0)
            add.l   d0,d3
            move.l  d3,(a0)
            move.l  4(a0),d2
            move.l  d2,d3
            sub.l   d1,d2
            move.l  d2,36(a0)
            add.l   d1,d3
            move.l  d3,4(a0)

            ; [1]: Fout[1] (8,12), Fout[5] (40,44)
            move.l  40(a0),d0           ; F2[1].r
            move.l  44(a0),d1           ; F2[1].i
            move.l  d0,d2
            add.l   d1,d2               ; r + i
            sub.l   d0,d1               ; i - r
            dc.w    $4C02,$6024         ; maac d2,d6,acc0 -> t.r
            dc.w    $4C01,$6035         ; maac d1,d6,acc1 -> t.i
            dc.w    $4E7A,$081C         ; d0 = t.r
            dc.w    $4E7A,$181D         ; d1 = t.i
            move.l  8(a0),d2
            move.l  d2,d3
            sub.l   d0,d2
            move.l  d2,40(a0)
            add.l   d0,d3
            move.l  d3,8(a0)
            move.l  12(a0),d2
            move.l  d2,d3
            sub.l   d1,d2
            move.l  d2,44(a0)
            add.l   d1,d3
            move.l  d3,12(a0)

            ; [2]: Fout[2] (16,20), Fout[6] (48,52), t.r=F2[2].i, t.i=-F2[2].r
            move.l  52(a0),d0           ; t.r = F2[2].i
            move.l  48(a0),d1
            neg.l   d1                  ; t.i = -F2[2].r
            move.l  16(a0),d2
            move.l  d2,d3
            sub.l   d0,d2
            move.l  d2,48(a0)
            add.l   d0,d3
            move.l  d3,16(a0)
            move.l  20(a0),d2
            move.l  d2,d3
            sub.l   d1,d2
            move.l  d2,52(a0)
            add.l   d1,d3
            move.l  d3,20(a0)

            ; [3]: Fout[3] (24,28), Fout[7] (56,60)
            move.l  56(a0),d0           ; F2[3].r
            move.l  60(a0),d1           ; F2[3].i
            move.l  d1,d2
            sub.l   d0,d2               ; i - r
            add.l   d0,d1               ; i + r
            dc.w    $4C02,$6024         ; maac d2,d6,acc0 -> t.r
            dc.w    $4C01,$6C35         ; msac d1,d6,acc1 -> t.i = -(i+r)*tw
            dc.w    $4E7A,$081C         ; d0 = t.r
            dc.w    $4E7A,$181D         ; d1 = t.i
            move.l  24(a0),d2
            move.l  d2,d3
            sub.l   d0,d2
            move.l  d2,56(a0)
            add.l   d0,d3
            move.l  d3,24(a0)
            move.l  28(a0),d2
            move.l  d2,d3
            sub.l   d1,d2
            move.l  d2,60(a0)
            add.l   d1,d3
            move.l  d3,28(a0)

            lea     64(a0),a0
            dbra.l  d7,.b2_loop
.b2_done:
            movem.l (sp)+,d2-d7
            rts

; void opus_kf_bfly3_mac(int32_t *Fout, uint32_t fstride, const int16_t *twiddles,
;                        uint32_t m, uint32_t N, uint32_t mm);
_opus_kf_bfly3_mac:
            movem.l d2-d7/a2-a6,-(sp)
            suba.w  #28,sp
            ; 44 + 4 + 28 = 76(sp): 76=Fout, 80=fstride, 84=tw, 88=m, 92=N, 96=mm
            ; 0(sp)=Fout_beg, 4(sp)=i, 8(sp)=N_m1, 12(sp)=mm_bytes, 16(sp)=fs1, 20(sp)=fs2, 24(sp)=k_rem
            move.l  76(sp),0(sp)
            clr.l   4(sp)
            move.l  92(sp),d0
            subq.l  #1,d0
            blt.w   .b3_done
            move.l  d0,8(sp)
            move.l  96(sp),d0
            lsl.l   #3,d0
            move.l  d0,12(sp)

            move.l  80(sp),d0           ; fstride
            lsl.l   #2,d0               ; *4 bytes
            move.l  d0,16(sp)
            add.l   d0,d0
            move.l  d0,20(sp)

            move.l  88(sp),d6           ; m
            lsl.l   #3,d6               ; d6 = m * 8
            move.l  d6,d7
            add.l   d7,d7               ; d7 = m2 * 8
            move.l  #-28378,d5
            swap    d5
            clr.w   d5                  ; epi3.i << 16

            dc.w    $4E7A,$081C
            dc.w    $4E7A,$081D

.b3_i_loop:
            move.l  4(sp),d0
            mulu.l  12(sp),d0
            movea.l 0(sp),a0
            adda.l  d0,a0               ; Fout
            movea.l 84(sp),a1           ; tw1
            movea.l a1,a2               ; tw2
            move.l  88(sp),d0
            subq.l  #1,d0
            move.l  d0,24(sp)           ; k_rem = m - 1

.b3_k_loop:
            ; scratch[1] = Fout[m] * *tw1 -> (a3, a4)
            move.l  (a0,d6.l),d0
            move.l  4(a0,d6.l),d1
            move.w  (a1),d2
            swap    d2
            clr.w   d2
            move.w  2(a1),d3
            swap    d3
            clr.w   d3
            adda.l  16(sp),a1
            dc.w    $4C00,$2024
            dc.w    $4C01,$3C24
            dc.w    $4C00,$3035
            dc.w    $4C01,$2035
            dc.w    $4E7A,$081C
            dc.w    $4E7A,$181D
            movea.l d0,a3               ; s1.r
            movea.l d1,a4               ; s1.i

            ; scratch[2] = Fout[m2] * *tw2 -> (d0, d1)
            move.l  (a0,d7.l),d0
            move.l  4(a0,d7.l),d1
            move.w  (a2),d2
            swap    d2
            clr.w   d2
            move.w  2(a2),d3
            swap    d3
            clr.w   d3
            adda.l  20(sp),a2
            dc.w    $4C00,$2024
            dc.w    $4C01,$3C24
            dc.w    $4C00,$3035
            dc.w    $4C01,$2035
            dc.w    $4E7A,$081C         ; s2.r
            dc.w    $4E7A,$181D         ; s2.i

            ; s0 = s1 - s2 -> (d2, d3); s3 = s1 + s2 -> (a3, a4)
            move.l  a3,d2
            sub.l   d0,d2               ; s0.r
            add.l   d0,a3               ; s3.r
            move.l  a4,d3
            sub.l   d1,d3               ; s0.i
            add.l   d1,a4               ; s3.i

            ; s0 *= epi3.i -> (d0, d1)
            dc.w    $4C02,$5024         ; maac d2,d5,acc0
            dc.w    $4C03,$5035         ; maac d3,d5,acc1

            ; Fout[m] = Fout[0] - HALF_OF(s3), Fout[0] += s3
            move.l  (a0),d4
            move.l  a3,d0
            asr.l   #1,d0
            move.l  d4,a5
            sub.l   d0,a5               ; a5 = Fout[m].r_mid
            add.l   a3,d4
            move.l  d4,(a0)

            move.l  4(a0),d4
            move.l  a4,d1
            asr.l   #1,d1
            move.l  d4,a6
            sub.l   d1,a6               ; a6 = Fout[m].i_mid
            add.l   a4,d4
            move.l  d4,4(a0)

            dc.w    $4E7A,$081C         ; d0 = s0.r * epi3.i
            dc.w    $4E7A,$181D         ; d1 = s0.i * epi3.i

            ; Fout[m2].r = Fout[m].r_mid + s0.i; Fout[m].r = Fout[m].r_mid - s0.i
            move.l  a5,d2
            add.l   d1,d2
            move.l  d2,(a0,d7.l)
            move.l  a5,d2
            sub.l   d1,d2
            move.l  d2,(a0,d6.l)

            ; Fout[m2].i = Fout[m].i_mid - s0.r; Fout[m].i = Fout[m].i_mid + s0.r
            move.l  a6,d2
            sub.l   d0,d2
            move.l  d2,4(a0,d7.l)
            move.l  a6,d2
            add.l   d0,d2
            move.l  d2,4(a0,d6.l)

            addq.l  #8,a0
            subq.l  #1,24(sp)
            bge.w   .b3_k_loop

            addq.l  #1,4(sp)
            subq.l  #1,8(sp)
            bge.w   .b3_i_loop

.b3_done:
            adda.w  #28,sp
            movem.l (sp)+,d2-d7/a2-a6
            rts

; void opus_kf_bfly5_mac(int32_t *Fout, uint32_t fstride, const int16_t *twiddles,
;                        uint32_t m, uint32_t N, uint32_t mm);
_opus_kf_bfly5_mac:
            movem.l d2-d7/a2-a6,-(sp)
            suba.w  #84,sp
            ; 44 + 4 + 84 = 132(sp):
            ; 132=Fout, 136=fstride, 140=tw, 144=m, 148=N, 152=mm
            ; Stack locals:
            ;  0..31:  s7.r(0), s7.i(4), s8.r(8), s8.i(12), s9.r(16), s9.i(20), s10.r(24), s10.i(28)
            ;  32..39: s0.r(32), s0.i(36)
            ;  40..47: s5.r(40), s5.i(44)
            ;  48: Fout_beg, 52: i, 56: N_m1, 60: mm_bytes
            ;  64: fs1, 68: fs2, 72: fs3, 76: fs4, 80: u_rem
            move.l  132(sp),48(sp)
            clr.l   52(sp)
            move.l  148(sp),d0
            subq.l  #1,d0
            blt.w   .b5_done
            move.l  d0,56(sp)
            move.l  152(sp),d0
            lsl.l   #3,d0
            move.l  d0,60(sp)           ; mm * 8

            move.l  136(sp),d0          ; fstride
            lsl.l   #2,d0               ; * 4 bytes
            move.l  d0,64(sp)           ; fs1
            move.l  d0,d1
            add.l   d1,d1
            move.l  d1,68(sp)           ; fs2
            add.l   d0,d1
            move.l  d1,72(sp)           ; fs3
            add.l   d0,d1
            move.l  d1,76(sp)           ; fs4

            move.l  144(sp),d6          ; m
            lsl.l   #3,d6               ; m * 8
            move.l  d6,d7
            add.l   d7,d7               ; m2 * 8
            move.l  d7,d5
            add.l   d6,d5               ; m3 * 8
            move.l  d7,d4
            add.l   d7,d4               ; m4 * 8 (keep in a6? No, need a6! Keep m4 in d4, reload tw or use a6 for Fout4!)

            dc.w    $4E7A,$081C
            dc.w    $4E7A,$081D

.b5_i_loop:
            move.l  52(sp),d0
            mulu.l  60(sp),d0
            movea.l 48(sp),a0
            adda.l  d0,a0               ; Fout0
            movea.l 140(sp),a1          ; tw1
            movea.l a1,a2               ; tw2
            movea.l a1,a3               ; tw3
            movea.l a1,a4               ; tw4
            move.l  144(sp),d0
            subq.l  #1,d0
            move.l  d0,80(sp)           ; u_rem = m - 1

.b5_u_loop:
            move.l  (a0),32(sp)         ; s0.r
            move.l  4(a0),36(sp)        ; s0.i

            ; s1 = Fout1 * tw1 -> (a5, a6)
            move.l  (a0,d6.l),d0
            move.l  4(a0,d6.l),d1
            move.w  (a1),d2
            swap    d2
            clr.w   d2
            move.w  2(a1),d3
            swap    d3
            clr.w   d3
            adda.l  64(sp),a1
            dc.w    $4C00,$2024
            dc.w    $4C01,$3C24
            dc.w    $4C00,$3035
            dc.w    $4C01,$2035
            dc.w    $4E7A,$081C
            dc.w    $4E7A,$181D
            movea.l d0,a5               ; s1.r
            movea.l d1,a6               ; s1.i

            ; s4 = Fout4 * tw4 -> (d0, d1)
            move.l  (a0,d4.l),d0
            move.l  4(a0,d4.l),d1
            move.w  (a4),d2
            swap    d2
            clr.w   d2
            move.w  2(a4),d3
            swap    d3
            clr.w   d3
            adda.l  76(sp),a4
            dc.w    $4C00,$2024
            dc.w    $4C01,$3C24
            dc.w    $4C00,$3035
            dc.w    $4C01,$2035
            dc.w    $4E7A,$081C         ; s4.r
            dc.w    $4E7A,$181D         ; s4.i

            ; s7 = s1 + s4, s10 = s1 - s4
            move.l  a5,d2
            add.l   d0,d2
            move.l  d2,0(sp)            ; s7.r
            move.l  a5,d2
            sub.l   d0,d2
            move.l  d2,24(sp)           ; s10.r
            move.l  a6,d2
            add.l   d1,d2
            move.l  d2,4(sp)            ; s7.i
            move.l  a6,d2
            sub.l   d1,d2
            move.l  d2,28(sp)           ; s10.i

            ; s2 = Fout2 * tw2 -> (a5, a6)
            move.l  (a0,d7.l),d0
            move.l  4(a0,d7.l),d1
            move.w  (a2),d2
            swap    d2
            clr.w   d2
            move.w  2(a2),d3
            swap    d3
            clr.w   d3
            adda.l  68(sp),a2
            dc.w    $4C00,$2024
            dc.w    $4C01,$3C24
            dc.w    $4C00,$3035
            dc.w    $4C01,$2035
            dc.w    $4E7A,$081C
            dc.w    $4E7A,$181D
            movea.l d0,a5               ; s2.r
            movea.l d1,a6               ; s2.i

            ; s3 = Fout3 * tw3 -> (d0, d1)
            move.l  (a0,d5.l),d0
            move.l  4(a0,d5.l),d1
            move.w  (a3),d2
            swap    d2
            clr.w   d2
            move.w  2(a3),d3
            swap    d3
            clr.w   d3
            adda.l  72(sp),a3
            dc.w    $4C00,$2024
            dc.w    $4C01,$3C24
            dc.w    $4C00,$3035
            dc.w    $4C01,$2035
            dc.w    $4E7A,$081C         ; s3.r
            dc.w    $4E7A,$181D         ; s3.i

            ; s8 = s2 + s3, s9 = s2 - s3
            move.l  a5,d2
            add.l   d0,d2
            move.l  d2,8(sp)            ; s8.r
            move.l  a5,d2
            sub.l   d0,d2
            move.l  d2,16(sp)           ; s9.r
            move.l  a6,d2
            add.l   d1,d2
            move.l  d2,12(sp)           ; s8.i
            move.l  a6,d2
            sub.l   d1,d2
            move.l  d2,20(sp)           ; s9.i

            ; Fout0 += s7 + s8
            move.l  32(sp),d0
            add.l   0(sp),d0
            add.l   8(sp),d0
            move.l  d0,(a0)
            move.l  36(sp),d0
            add.l   4(sp),d0
            add.l   12(sp),d0
            move.l  d0,4(a0)

            ; ya.r = 10126 << 16 = $278E0000, yb.r = -26510 << 16 = $98720000
            move.l  #$278E0000,d2       ; ya.r << 16
            move.l  #$98720000,d3       ; yb.r << 16

            ; s5 = s0 + s7*ya.r + s8*yb.r -> 40(sp), 44(sp)
            move.l  0(sp),d0            ; s7.r
            move.l  8(sp),d1            ; s8.r
            dc.w    $4C00,$2024         ; maac d0,d2,acc0
            dc.w    $4C01,$3024         ; maac d1,d3,acc0
            dc.w    $4C00,$3035         ; maac d0,d3,acc1 (s11.r part!)
            dc.w    $4C01,$2035         ; maac d1,d2,acc1
            dc.w    $4E7A,$081C         ; d0 = s7.r*ya.r + s8.r*yb.r
            dc.w    $4E7A,$181D         ; d1 = s7.r*yb.r + s8.r*ya.r
            add.l   32(sp),d0
            move.l  d0,40(sp)           ; s5.r
            add.l   32(sp),d1
            movea.l d1,a5               ; a5 = s11.r

            move.l  4(sp),d0            ; s7.i
            move.l  12(sp),d1           ; s8.i
            dc.w    $4C00,$2024
            dc.w    $4C01,$3024
            dc.w    $4C00,$3035
            dc.w    $4C01,$2035
            dc.w    $4E7A,$081C
            dc.w    $4E7A,$181D
            add.l   36(sp),d0
            move.l  d0,44(sp)           ; s5.i
            add.l   36(sp),d1
            movea.l d1,a6               ; a6 = s11.i

            ; ya.i = -31164 << 16 = $86440000, yb.i = -19261 << 16 = $B4C30000
            move.l  #$86440000,d2       ; ya.i << 16
            move.l  #$B4C30000,d3       ; yb.i << 16

            ; s6.r = s10.i*ya.i + s9.i*yb.i -> ACC0
            ; s12.r = s9.i*ya.i - s10.i*yb.i -> ACC1
            move.l  28(sp),d0           ; s10.i
            move.l  20(sp),d1           ; s9.i
            dc.w    $4C00,$2024         ; s10.i * ya.i -> acc0
            dc.w    $4C01,$3024         ; + s9.i * yb.i -> acc0
            dc.w    $4C01,$2035         ; s9.i * ya.i -> acc1
            dc.w    $4C00,$3C35         ; - s10.i * yb.i -> acc1
            dc.w    $4E7A,$081C         ; d0 = s6.r
            dc.w    $4E7A,$181D         ; d1 = s12.r

            ; Fout1.r = s5.r - s6.r, Fout4.r = s5.r + s6.r
            move.l  40(sp),d2
            move.l  d2,d3
            sub.l   d0,d2
            move.l  d2,(a0,d6.l)
            add.l   d0,d3
            move.l  d3,(a0,d4.l)

            ; Fout2.r = s11.r + s12.r, Fout3.r = s11.r - s12.r
            move.l  a5,d0
            add.l   d1,d0
            move.l  d0,(a0,d7.l)
            sub.l   d1,a5
            move.l  a5,(a0,d5.l)

            ; s6.i = -(s10.r*ya.i + s9.r*yb.i) -> -ACC0
            ; s12.i = s10.r*yb.i - s9.r*ya.i -> ACC1
            move.l  #$86440000,d2       ; ya.i << 16
            move.l  #$B4C30000,d3       ; yb.i << 16
            move.l  24(sp),d0           ; s10.r
            move.l  16(sp),d1           ; s9.r
            dc.w    $4C00,$2024         ; s10.r * ya.i -> acc0
            dc.w    $4C01,$3024         ; + s9.r * yb.i -> acc0
            dc.w    $4C00,$3035         ; s10.r * yb.i -> acc1
            dc.w    $4C01,$2C35         ; - s9.r * ya.i -> acc1
            dc.w    $4E7A,$081C         ; d0 = -s6.i
            neg.l   d0                  ; d0 = s6.i
            dc.w    $4E7A,$181D         ; d1 = s12.i

            ; Fout1.i = s5.i - s6.i, Fout4.i = s5.i + s6.i
            move.l  44(sp),d2
            move.l  d2,d3
            sub.l   d0,d2
            move.l  d2,4(a0,d6.l)
            add.l   d0,d3
            move.l  d3,4(a0,d4.l)

            ; Fout2.i = s11.i + s12.i, Fout3.i = s11.i - s12.i
            move.l  a6,d0
            add.l   d1,d0
            move.l  d0,4(a0,d7.l)
            sub.l   d1,a6
            move.l  a6,4(a0,d5.l)

            addq.l  #8,a0
            subq.l  #1,80(sp)
            bge.w   .b5_u_loop

            addq.l  #1,52(sp)
            subq.l  #1,56(sp)
            bge.w   .b5_i_loop

.b5_done:
            adda.w  #84,sp
            movem.l (sp)+,d2-d7/a2-a6
            rts
            end
