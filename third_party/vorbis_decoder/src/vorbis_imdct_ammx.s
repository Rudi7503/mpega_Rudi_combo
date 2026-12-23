; aac_cfft_ammx.s
; Apollo 68080 AMMX 512-point Complex IFFT (SoA Q15 with dynamic block-exponent)
; Uses hardware BFLYw ($fe09,$8c1d / $8e1d) + pmulh + paddw/psubw
; vasmm68k_mot -Fhunk -m68080 -opt-speed

            section code,code

            xdef    _vorbis_imdct_2048_ammx

; void aac_cfftb_512_ammx(int32_t *Z1, int16_t *work_i16,
;                         const int16_t *wa_re, const int16_t *wa_im);
; work_i16 layout (4096 bytes = cfft->work):
;   +0    : c_re[512]
;   +1024 : c_im[512]
;   +2048 : ch_re[512]
;   +3072 : ch_im[512]
_aac_cfftb_512_ammx:
            movem.l d2-d7/a2-a6,-(sp)
            ; 11 regs = 44B + 4B ret = 48(sp)
            ; args: 48(sp)=Z1, 52(sp)=work, 56(sp)=wa_re, 60(sp)=wa_im

            ; 1) Scan Z1[0..511] (1024 longs) for max abs -> block shift (4x unrolled)
            movea.l 48(sp),a0           ; Z1
            moveq   #0,d0               ; or_abs
            move.w  #255,d7
.scan_loop:
            move.l  (a0)+,d1
            bpl.s   .sp0
            neg.l   d1
.sp0:       or.l    d1,d0
            move.l  (a0)+,d1
            bpl.s   .sp1
            neg.l   d1
.sp1:       or.l    d1,d0
            move.l  (a0)+,d1
            bpl.s   .sp2
            neg.l   d1
.sp2:       or.l    d1,d0
            move.l  (a0)+,d1
            bpl.s   .sp3
            neg.l   d1
.sp3:       or.l    d1,d0
            dbra    d7,.scan_loop

            moveq   #23,d2               ; shift = 0
            tst.l   d0
            beq.s   .shift_ok
            bfffo   d0{0:32},d1         ; d1 = leading zeros (0..31)
            moveq   #21,d2              ; 31 - 10 = 21 (max_abs >> shift <= 2047, 16x headroom)
            sub.l   d1,d2
            bpl.s   .shift_ok
            moveq   #0,d2
.shift_ok:
            move.l  d2,-(sp)            ; save shift at 0(sp)! (args now +4: 52=Z1, 56=work, 60=wa_re, 64=wa_im)

            ; 2) Pack Z1 -> c_re (+0), c_im (+1024)
            movea.l 52(sp),a0           ; Z1
            movea.l 56(sp),a1           ; c_re
            lea     1024(a1),a2         ; c_im
            move.w  #511,d7
.pack_loop:
            move.l  (a0)+,d0
            asr.l   d2,d0
            move.w  d0,(a1)+
            move.l  (a0)+,d0
            asr.l   d2,d0
            move.w  d0,(a2)+
            dbra    d7,.pack_loop

            ; 3) Stage 1: passf2pos (ido=256, l1=1, c -> ch, wa=&tab[0])
            movea.l 56(sp),a0           ; c_re
            lea     512(a0),a1          ; c_re + 256
            movea.l 60(sp),a2           ; wa_re
            movea.l 64(sp),a3           ; wa_im
            lea     2048(a0),a4         ; ch_re
            lea     3072(a0),a5         ; ch_im
            lea     1024(a0),a6         ; c_im
            moveq   #63,d7              ; 256 / 4 - 1
.s1_loop:
            load    (a0)+,e0            ; cc0_re
            load    (a1)+,e1            ; cc1_re
            dc.w    $fe09,$8c1d         ; e4=ch0_re, e5=t2_re
            store   e4,(a4)+

            load    (a6)+,e0            ; cc0_im
            load    504(a6),e1          ; cc1_im (512 - 8 = 504 since a6 advanced +8)
            dc.w    $fe09,$8e1d         ; e6=ch0_im, e7=t2_im
            store   e6,(a5)+

            load    (a2)+,e0            ; wa_re
            load    (a3)+,e1            ; wa_im
            pmulh   e0,e7,e2            ; t2_im * wa_re
            pmulh   e1,e5,e3            ; t2_re * wa_im
            paddw   e3,e2,e2
            paddw   e2,e2,e2
            store   e2,504(a5)          ; ch1_im (a5 already +8, +512-8 = +504)

            pmulh   e0,e5,e2            ; t2_re * wa_re
            pmulh   e1,e7,e3            ; t2_im * wa_im
            psubw   e3,e2,e2
            paddw   e2,e2,e2
            store   e2,504(a4)          ; ch1_re
            dbra    d7,.s1_loop

            ; 4) Stage 2: passf4pos (l1=2, ido=64, ch -> c, wa=&tab[256])
            movea.l 56(sp),a2           ; c_re (dst)
            lea     1024(a2),a3         ; c_im (dst)
            lea     2048(a2),a0         ; ch_re (src)
            lea     3072(a2),a1         ; ch_im (src)
            movea.l 60(sp),a4
            lea     512(a4),a4          ; wa_re + 256*2
            movea.l 64(sp),a5
            lea     512(a5),a5          ; wa_im + 256*2
            moveq   #1,d4               ; l1 - 1 = 1
            moveq   #15,d3              ; ido/4 - 1 = 15
            move.l  #128,d6             ; ido_bytes = 64 * 2
            bsr.w   p4_ammx_stage

            ; 5) Stage 3: passf4pos (l1=8, ido=16, c -> ch, wa=&tab[448])
            movea.l 56(sp),a0           ; c_re (src)
            lea     1024(a0),a1         ; c_im (src)
            lea     2048(a0),a2         ; ch_re (dst)
            lea     3072(a0),a3         ; ch_im (dst)
            movea.l 60(sp),a4
            lea     896(a4),a4          ; wa_re + 448*2
            movea.l 64(sp),a5
            lea     896(a5),a5          ; wa_im + 448*2
            moveq   #7,d4               ; l1 - 1 = 7
            moveq   #3,d3               ; ido/4 - 1 = 3
            moveq   #32,d6              ; ido_bytes = 16 * 2
            bsr.w   p4_ammx_stage

            ; 6) Stage 4: passf4pos (l1=32, ido=4, ch -> c, wa=&tab[496])
            movea.l 56(sp),a2           ; c_re (dst)
            lea     1024(a2),a3         ; c_im (dst)
            lea     2048(a2),a0         ; ch_re (src)
            lea     3072(a2),a1         ; ch_im (src)
            movea.l 60(sp),a4
            lea     992(a4),a4          ; wa_re + 496*2
            movea.l 64(sp),a5
            lea     992(a5),a5          ; wa_im + 496*2
            moveq   #31,d4              ; l1 - 1 = 31
            moveq   #0,d3               ; ido/4 - 1 = 0
            moveq   #8,d6               ; ido_bytes = 4 * 2
            bsr.w   p4_ammx_stage

            ; 7) Stage 5: passf4pos (l1=128, ido=1, c -> Z1 directly with asl.l shift!)
            move.l  (sp)+,d6            ; shift (stack restored!)
            movea.l 52(sp),a0           ; c_re
            lea     1024(a0),a1         ; c_im
            movea.l 48(sp),a2           ; Z1 (ch0)
            lea     1024(a2),a3         ; Z1 + 128 (ch1)
            lea     1024(a3),a4         ; Z1 + 256 (ch2)
            lea     1024(a4),a5         ; Z1 + 384 (ch3)
            moveq   #127,d7             ; l1 - 1 = 127
.s5_loop:
            move.w  (a0)+,d0            ; cc0_re
            ext.l   d0
            move.w  (a0)+,d2            ; cc1_re
            ext.l   d2
            move.w  (a0)+,d1            ; cc2_re
            ext.l   d1
            move.w  (a0)+,d3            ; cc3_re
            ext.l   d3

            move.l  d0,d4
            sub.l   d1,d4               ; t1_re
            add.l   d1,d0               ; t2_re
            move.l  d2,d5
            sub.l   d3,d5               ; t4_im = cc1_re - cc3_re
            add.l   d3,d2               ; t3_re = cc1_re + cc3_re

            ; ch0_re, ch2_re
            move.l  d0,d1
            add.l   d2,d1
            asl.l   d6,d1
            move.l  d1,(a2)+            ; ch0_re
            sub.l   d2,d0
            asl.l   d6,d0
            move.l  d0,(a4)+            ; ch2_re

            ; Save t1_re (d4), t4_im (d5) in temp? Use a6 for t1_re, -() for t4_im?
            ; Wait: d0, d1, d2, d3 are free now!
            movea.l d4,a6               ; save t1_re
            move.l  d5,-(sp)            ; save t4_im

            move.w  (a1)+,d0            ; cc0_im
            ext.l   d0
            move.w  (a1)+,d2            ; cc1_im
            ext.l   d2
            move.w  (a1)+,d1            ; cc2_im
            ext.l   d1
            move.w  (a1)+,d3            ; cc3_im
            ext.l   d3

            move.l  d0,d4
            sub.l   d1,d4               ; t1_im
            add.l   d1,d0               ; t2_im
            move.l  d3,d5
            sub.l   d2,d5               ; t4_re = cc3_im - cc1_im
            add.l   d2,d3               ; t3_im = cc3_im + cc1_im

            ; ch0_im, ch2_im
            move.l  d0,d1
            add.l   d3,d1
            asl.l   d6,d1
            move.l  d1,(a2)+            ; ch0_im
            sub.l   d3,d0
            asl.l   d6,d0
            move.l  d0,(a4)+            ; ch2_im

            ; ch1_re, ch3_re: t1_re +/- t4_re (a6 +/- d5)
            move.l  a6,d0
            move.l  d0,d1
            add.l   d5,d0
            asl.l   d6,d0
            move.l  d0,(a3)+            ; ch1_re
            sub.l   d5,d1
            asl.l   d6,d1
            move.l  d1,(a5)+            ; ch3_re

            ; ch1_im, ch3_im: t1_im +/- t4_im (d4 +/- (sp)+)
            move.l  (sp)+,d5            ; t4_im
            move.l  d4,d0
            add.l   d5,d0
            asl.l   d6,d0
            move.l  d0,(a3)+            ; ch1_im
            sub.l   d5,d4
            asl.l   d6,d4
            move.l  d4,(a5)+            ; ch3_im

            dbra    d7,.s5_loop

            movem.l (sp)+,d2-d7/a2-a6
            rts

; Shared AMMX 4-wide Radix-4 stage helper
; Inputs: a0=cc_re, a1=cc_im, a2=ch_re, a3=ch_im, a4=wa_re, a5=wa_im
;         d6=ido*2, d4=l1-1, d3=ido/4-1
p4_ammx_stage:
            move.l  d6,d7
            add.l   d7,d7               ; d7 = 2 * ido_bytes
            move.l  d6,d5
            add.l   d7,d5               ; d5 = 3 * ido_bytes
            move.l  a5,-(sp)            ; 4(sp) = wa_im_base
            move.l  a4,-(sp)            ; 0(sp) = wa_re_base

.p4a_k:
            movea.l 0(sp),a4
            movea.l 4(sp),a5
            move.l  d3,d2               ; i = ido/4 - 1
.p4a_i:
            ; Real butterfly
            load    (a0),e0             ; cc0_re
            load    (a0,d7.l),e1        ; cc2_re
            dc.w    $fe09,$8c1d         ; e4=t2_re, e5=t1_re
            load    (a0,d6.l),e0        ; cc1_re
            load    (a0,d5.l),e1        ; cc3_re
            dc.w    $fe09,$8e1d         ; e6=t3_re, e7=t4_im
            paddw   e6,e4,e8            ; ch0_re = t2_re + t3_re
            store   e8,(a2)
            psubw   e6,e4,e8            ; e8 = c3_re = t2_re - t3_re
            por     e5,e5,e9            ; e9 = t1_re
            por     e7,e7,e10           ; e10 = t4_im

            ; Imag butterfly
            load    (a1),e0             ; cc0_im
            load    (a1,d7.l),e1        ; cc2_im
            dc.w    $fe09,$8c1d         ; e4=t2_im, e5=t1_im
            load    (a1,d6.l),e0        ; cc1_im
            load    (a1,d5.l),e1        ; cc3_im
            dc.w    $fe09,$8e1d         ; e6=t3_im, e7=-t4_re (cc1_im - cc3_im)
            psubw   e7,e9,e11           ; e11 = c2_re = t1_re + t4_re
            paddw   e7,e9,e12           ; e12 = c4_re = t1_re - t4_re
            paddw   e6,e4,e0
            store   e0,(a3)             ; ch0_im = t2_im + t3_im
            psubw   e6,e4,e13           ; e13 = c3_im = t2_im - t3_im
            paddw   e10,e5,e14          ; e14 = c2_im = t1_im + t4_im
            psubw   e10,e5,e15          ; e15 = c4_im = t1_im - t4_im

            ; ch1 = ComplexMult(c2_im=e14, c2_re=e11, wa1)
            load    (a4),e0             ; wa1_re
            load    (a5),e1             ; wa1_im
            pmulh   e0,e14,e2
            pmulh   e1,e11,e3
            paddw   e3,e2,e2
            paddw   e2,e2,e2
            store   e2,256(a3)          ; ch1_im
            pmulh   e0,e11,e2
            pmulh   e1,e14,e3
            psubw   e3,e2,e2
            paddw   e2,e2,e2
            store   e2,256(a2)          ; ch1_re

            ; ch2 = ComplexMult(c3_im=e13, c3_re=e8, wa2)
            load    (a4,d6.l),e0        ; wa2_re
            load    (a5,d6.l),e1        ; wa2_im
            pmulh   e0,e13,e2
            pmulh   e1,e8,e3
            paddw   e3,e2,e2
            paddw   e2,e2,e2
            store   e2,512(a3)          ; ch2_im
            pmulh   e0,e8,e2
            pmulh   e1,e13,e3
            psubw   e3,e2,e2
            paddw   e2,e2,e2
            store   e2,512(a2)          ; ch2_re

            ; ch3 = ComplexMult(c4_im=e15, c4_re=e12, wa3)
            load    (a4,d7.l),e0        ; wa3_re
            load    (a5,d7.l),e1        ; wa3_im
            pmulh   e0,e15,e2
            pmulh   e1,e12,e3
            paddw   e3,e2,e2
            paddw   e2,e2,e2
            store   e2,768(a3)          ; ch3_im
            pmulh   e0,e12,e2
            pmulh   e1,e15,e3
            psubw   e3,e2,e2
            paddw   e2,e2,e2
            store   e2,768(a2)          ; ch3_re

            addq.l  #8,a0
            addq.l  #8,a1
            addq.l  #8,a2
            addq.l  #8,a3
            addq.l  #8,a4
            addq.l  #8,a5
            dbra    d2,.p4a_i

            adda.l  d5,a0
            adda.l  d5,a1
            dbra    d4,.p4a_k

            addq.l  #8,sp
            rts

; void aac_imdct_2048_ammx(const int32_t *X_in, int32_t *X_out, int16_t *work_i16,
;                          const int16_t *sc_re, const int16_t *sc_im,
;                          const int16_t *wa_re, const int16_t *wa_im);
_vorbis_imdct_2048_ammx:
            movem.l d2-d7/a2-a6,-(sp)
            ; 11 regs = 44B + 4B ret = 48(sp)
            ; 48=X_in, 52=X_out, 56=work, 60=sc_re, 64=sc_im, 68=wa_re, 72=wa_im

            ; 1) Scan X_in[0..1023] for max abs -> block shift
            movea.l 48(sp),a0           ; X_in
            moveq   #0,d0
            move.w  #1023,d7
.im_scan:
            move.l  (a0)+,d1
            bpl.s   .im_spos
            neg.l   d1
.im_spos:
            or.l    d1,d0
            dbra    d7,.im_scan

            moveq   #0,d2
            tst.l   d0
            beq.s   .im_shok
            bfffo   d0{0:32},d1
            moveq   #18,d2              ; max_abs >> shift <= 16383 (per-stage dynamic scaling!)
            sub.l   d1,d2
            bpl.s   .im_shok
            moveq   #0,d2
.im_shok:
            move.l  d2,-(sp)            ; 0(sp)=shift; args +4: 52=X_in, 56=X_out, 60=work, 64=sc_re, 68=sc_im, 72=wa_re, 76=wa_im

            ; 2) Pack X_in[2*k] -> work+2048 (x1), X_in[1023-2*k] -> work+3072 (x2)
            movea.l 52(sp),a0           ; X_in
            lea     4096(a0),a1         ; &X_in[1024]
            movea.l 60(sp),a2           ; work
            lea     2048(a2),a2         ; x1
            lea     1024(a2),a3         ; x2
            move.w  #511,d7
.im_pack:
            move.l  (a0),d0
            addq.l  #8,a0
            asr.l   d2,d0
            move.w  d0,(a2)+
            subq.l  #8,a1
            move.l  4(a1),d0
            asr.l   d2,d0
            move.w  d0,(a3)+
            dbra    d7,.im_pack

            ; 3) pre-IFFT (128 * 4-wide AMMX -> c_re +0, c_im +1024)
            movea.l 60(sp),a4           ; c_re
            lea     1024(a4),a5         ; c_im
            lea     2048(a4),a0         ; x1
            lea     3072(a4),a1         ; x2
            movea.l 64(sp),a2           ; sc_re
            movea.l 68(sp),a3           ; sc_im
            moveq   #127,d7
.im_pre:
            load    (a0)+,e0            ; x1
            load    (a1)+,e1            ; x2
            load    (a2)+,e2            ; sc_re
            load    (a3)+,e3            ; sc_im
            pmulh   e0,e2,e4
            pmulh   e1,e3,e5
            paddw   e5,e4,e4
            paddw   e4,e4,e4
            store   e4,(a5)+            ; IM(Z1)
            pmulh   e1,e2,e4
            pmulh   e0,e3,e5
            psubw   e5,e4,e4
            paddw   e4,e4,e4
            store   e4,(a4)+            ; RE(Z1)
            dbra    d7,.im_pre

            ; Per-stage check before Stage 1 (passf2pos: growth <= 2x -> threshold 12287)
            movea.l 60(sp),a0
            move.w  #12287,d0
            bsr.w   v_rescale_1024
            add.l   d0,0(sp)

            ; 4) FFT Stage 1: passf2pos (ido=256, l1=1, c -> ch, wa=&tab[0])
            movea.l 60(sp),a0           ; c_re
            lea     512(a0),a1          ; c_re + 256
            movea.l 72(sp),a2           ; wa_re
            movea.l 76(sp),a3           ; wa_im
            lea     2048(a0),a4         ; ch_re
            lea     3072(a0),a5         ; ch_im
            lea     1024(a0),a6         ; c_im
            moveq   #63,d7
.im_s1:
            load    (a0)+,e0
            load    (a1)+,e1
            dc.w    $fe09,$8c1d
            store   e4,(a4)+

            load    (a6)+,e0
            load    504(a6),e1
            dc.w    $fe09,$8e1d
            store   e6,(a5)+

            load    (a2)+,e0
            load    (a3)+,e1
            pmulh   e0,e7,e2
            pmulh   e1,e5,e3
            paddw   e3,e2,e2
            paddw   e2,e2,e2
            store   e2,504(a5)

            pmulh   e0,e5,e2
            pmulh   e1,e7,e3
            psubw   e3,e2,e2
            paddw   e2,e2,e2
            store   e2,504(a4)
            dbra    d7,.im_s1

            ; Per-stage check before Stage 2 (passf4pos: growth <= 4x -> threshold 8191)
            movea.l 60(sp),a0
            lea     2048(a0),a0
            move.w  #8191,d0
            bsr.w   v_rescale_1024
            add.l   d0,0(sp)

            ; 5) FFT Stage 2: passf4pos (l1=2, ido=64, ch -> c, wa=&tab[256])
            movea.l 60(sp),a2
            lea     1024(a2),a3
            lea     2048(a2),a0
            lea     3072(a2),a1
            movea.l 72(sp),a4
            lea     512(a4),a4
            movea.l 76(sp),a5
            lea     512(a5),a5
            moveq   #1,d4
            moveq   #15,d3
            move.l  #128,d6
            bsr.w   p4_ammx_stage

            ; Per-stage check before Stage 3 (passf4pos: growth <= 4x -> threshold 8191)
            movea.l 60(sp),a0
            move.w  #8191,d0
            bsr.w   v_rescale_1024
            add.l   d0,0(sp)

            ; 6) FFT Stage 3: passf4pos (l1=8, ido=16, c -> ch, wa=&tab[448])
            movea.l 60(sp),a0
            lea     1024(a0),a1
            lea     2048(a0),a2
            lea     3072(a0),a3
            movea.l 72(sp),a4
            lea     896(a4),a4
            movea.l 76(sp),a5
            lea     896(a5),a5
            moveq   #7,d4
            moveq   #3,d3
            moveq   #32,d6
            bsr.w   p4_ammx_stage

            ; Per-stage check before Stage 4 (passf4pos: growth <= 4x -> threshold 8191)
            movea.l 60(sp),a0
            lea     2048(a0),a0
            move.w  #8191,d0
            bsr.w   v_rescale_1024
            add.l   d0,0(sp)

            ; 7) FFT Stage 4: passf4pos (l1=32, ido=4, ch -> c, wa=&tab[496])
            movea.l 60(sp),a2
            lea     1024(a2),a3
            lea     2048(a2),a0
            lea     3072(a2),a1
            movea.l 72(sp),a4
            lea     992(a4),a4
            movea.l 76(sp),a5
            lea     992(a5),a5
            moveq   #31,d4
            moveq   #0,d3
            moveq   #8,d6
            bsr.w   p4_ammx_stage

            ; Per-stage check before Stage 5 (passf4pos: growth <= 4x -> threshold 8191)
            movea.l 60(sp),a0
            move.w  #8191,d0
            bsr.w   v_rescale_1024
            add.l   d0,0(sp)

            ; 8) FFT Stage 5: passf4pos (l1=128, ido=1, c -> ch int16_t)
            movea.l 60(sp),a0           ; c_re
            lea     1024(a0),a1         ; c_im
            lea     2048(a0),a2         ; ch_re (ch0)
            lea     256(a2),a3          ; ch1_re
            lea     256(a3),a4          ; ch2_re
            lea     256(a4),a5          ; ch3_re
            moveq   #127,d7
.im_s5:
            move.w  (a0)+,d0            ; cc0_re
            move.w  (a0)+,d2            ; cc1_re
            move.w  (a0)+,d1            ; cc2_re
            move.w  (a0)+,d3            ; cc3_re
            move.w  d0,d4
            sub.w   d1,d4               ; t1_re
            add.w   d1,d0               ; t2_re
            move.w  d2,d5
            sub.w   d3,d5               ; t4_im
            add.w   d3,d2               ; t3_re

            move.w  d0,d1
            add.w   d2,d1
            move.w  d1,(a2)             ; ch0_re
            sub.w   d2,d0
            move.w  d0,(a4)             ; ch2_re

            move.w  d4,d6               ; save t1_re
            move.w  d5,-(sp)            ; save t4_im

            move.w  (a1)+,d0            ; cc0_im
            move.w  (a1)+,d2            ; cc1_im
            move.w  (a1)+,d1            ; cc2_im
            move.w  (a1)+,d3            ; cc3_im
            move.w  d0,d4
            sub.w   d1,d4               ; t1_im
            add.w   d1,d0               ; t2_im
            move.w  d3,d5
            sub.w   d2,d5               ; t4_re
            add.w   d2,d3               ; t3_im

            move.w  d0,d1
            add.w   d3,d1
            move.w  d1,1024(a2)         ; ch0_im
            addq.l  #2,a2
            sub.w   d3,d0
            move.w  d0,1024(a4)         ; ch2_im
            addq.l  #2,a4

            move.w  d6,d0
            add.w   d5,d0
            move.w  d0,(a3)             ; ch1_re
            sub.w   d5,d6
            move.w  d6,(a5)             ; ch3_re

            move.w  (sp)+,d5            ; t4_im
            move.w  d4,d0
            add.w   d5,d0
            move.w  d0,1024(a3)         ; ch1_im
            addq.l  #2,a3
            sub.w   d5,d4
            move.w  d4,1024(a5)         ; ch3_im
            addq.l  #2,a5
            dbra    d7,.im_s5

            ; 9) post-IFFT (128 * 4-wide AMMX, ch -> c)
            movea.l 60(sp),a4           ; c_re (dst)
            lea     1024(a4),a5         ; c_im (dst)
            lea     2048(a4),a0         ; ch_re (src)
            lea     3072(a4),a1         ; ch_im (src)
            movea.l 64(sp),a2           ; sc_re
            movea.l 68(sp),a3           ; sc_im
            moveq   #127,d7
.im_post:
            load    (a0)+,e0            ; re
            load    (a1)+,e1            ; im
            load    (a2)+,e2            ; sc_re
            load    (a3)+,e3            ; sc_im
            pmulh   e1,e2,e4
            pmulh   e0,e3,e5
            paddw   e5,e4,e4
            paddw   e4,e4,e4
            store   e4,(a5)+            ; IM(Z1)
            pmulh   e0,e2,e4
            pmulh   e1,e3,e5
            psubw   e5,e4,e4
            paddw   e4,e4,e4
            store   e4,(a4)+            ; RE(Z1)
            dbra    d7,.im_post

            ; 10) Reordering (c_re +0, c_im +1024 -> X_out int32_t with asl.l shift)
            move.l  (sp)+,d6            ; shift (stack restored!)
            movea.l 56(sp),a0           ; work
            lea     512(a0),a1          ; c_re + N8 (backward)
            movea.l a1,a2               ; c_re + N8 (forward)
            lea     512(a1),a3          ; c_re + N4 (backward)
            movea.l 52(sp),a4           ; X_out
            lea     2048(a4),a5         ; X_out + N4
            lea     2048(a5),a6         ; X_out + N2
            move.l  #2048,d5            ; N4 * 4 bytes
            move.w  #255,d7             ; N8 - 1 = 255
.im_reord:
            ; IM(Z1[N8 + m]) = 1024(a2), RE(Z1[N8 + m]) = (a2)+
            move.w  1024(a2),d1
            ext.l   d1
            asl.l   d6,d1
            move.w  (a2)+,d4
            ext.l   d4
            asl.l   d6,d4

            move.w  -(a1),d2            ; RE(Z1[N8 - 1 - m])
            neg.w   d2
            ext.l   d2
            asl.l   d6,d2
            move.w  1024(a1),d3         ; IM(Z1[N8 - 1 - m])
            neg.w   d3
            ext.l   d3
            asl.l   d6,d3

            move.l  d1,(a4)+            ; X_out[2*m]
            move.l  d2,(a4)+            ; X_out[2*m + 1]

            move.w  (a0)+,d0            ; RE(Z1[m])
            ext.l   d0
            asl.l   d6,d0
            move.w  1022(a0),d1         ; IM(Z1[m]) (1024-2 since a0+2)
            neg.w   d1
            ext.l   d1
            asl.l   d6,d1

            move.w  -(a3),d2            ; RE(Z1[N4 - 1 - m])
            ext.l   d2
            asl.l   d6,d2
            move.l  d0,(a5)+            ; X_out[N4 + 2*m]
            move.w  1024(a3),d0         ; IM(Z1[N4 - 1 - m])
            neg.w   d0
            ext.l   d0
            asl.l   d6,d0
            move.l  d0,(a5)+            ; X_out[N4 + 2*m + 1]

            move.l  d1,0(a6,d5.l)       ; X_out[N2 + N4 + 2*m]
            move.l  d2,4(a6,d5.l)       ; X_out[N2 + N4 + 2*m + 1]
            move.l  d4,(a6)+            ; X_out[N2 + 2*m]
            move.l  d3,(a6)+            ; X_out[N2 + 2*m + 1]
            dbra    d7,.im_reord

            movem.l (sp)+,d2-d7/a2-a6
            rts

; v_rescale_1024:
;   a0 = ptr to 1024 contiguous int16_t (2048 bytes, 8-byte aligned)
;   d0.w = max safe magnitude (e.g. 8191, 12287)
;   returns d0.l = extra_shift (0, 1, or 2) applied in-place
;   Uses 4-wide AMMX pmaxw/por? Even faster & 100% exact: 8-word unrolled 68080 OR-scan!
v_rescale_1024:
            movem.l d2-d5/a0,-(sp)
            move.w  d0,d3               ; threshold
            moveq   #0,d2               ; or_abs (low word)
            moveq   #0,d5               ; or_abs2 (parallel chain -> zero stall!)
            move.w  #255,d4             ; 256 * 4 words = 1024 words
.vr_scan:
            move.w  (a0)+,d1
            bpl.s   .vr_p0
            neg.w   d1
.vr_p0:
            or.w    d1,d2
            move.w  (a0)+,d1
            bpl.s   .vr_p1
            neg.w   d1
.vr_p1:
            or.w    d1,d5
            move.w  (a0)+,d1
            bpl.s   .vr_p2
            neg.w   d1
.vr_p2:
            or.w    d1,d2
            move.w  (a0)+,d1
            bpl.s   .vr_p3
            neg.w   d1
.vr_p3:
            or.w    d1,d5
            dbra    d4,.vr_scan
            or.w    d5,d2

            moveq   #0,d0               ; extra_shift = 0
            andi.l  #$0000ffff,d2
            cmp.w   d3,d2
            bls.s   .vr_done
            moveq   #1,d0
            lsr.w   #1,d2
            cmp.w   d3,d2
            bls.s   .vr_apply
            moveq   #2,d0
.vr_apply:
            movea.l 16(sp),a0           ; saved a0 (4 regs d2-d5 = 16 bytes)
            move.w  #511,d4             ; 2x unrolled
.vr_sh:
            move.w  (a0),d1
            asr.w   d0,d1
            move.w  d1,(a0)+
            move.w  (a0),d1
            asr.w   d0,d1
            move.w  d1,(a0)+
            dbra    d4,.vr_sh
.vr_done:
            movem.l (sp)+,d2-d5/a0
            rts
            end
