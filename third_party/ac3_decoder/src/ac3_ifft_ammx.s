; ac3_ifft_ammx.s
; Apollo 68080 AMMX 128-point Complex DFT (DIF 2x4x4x4, SoA Q15 + block shift)
; Matches liba52 ifft128() with natural-order input and natural-order output!
; Uses hardware BFLYw ($fe09,$8c1d / $8e1d) + pmulh + paddw/psubw
; vasmm68k_mot -Fhunk -m68080 -opt-speed
;
; work_i16 layout (1024 bytes):
;   +0   : c_re[128]
;   +256 : c_im[128]
;   +512 : ch_re[128]
;   +768 : ch_im[128]
;
; wa_re / wa_im layout (124 int16_t each):
;   +0   : Stage 1 (64 elems, w[i] = exp(-j*2*pi*i/128))
;   +128 : Stage 2 (48 elems: w1[0..15], w2[0..15], w3[0..15])
;   +224 : Stage 3 (12 elems: w1[0..3],  w2[0..3],  w3[0..3])

            section code,code

            xdef    _ac3_ifft128_ammx
            xdef    _ac3_imdct512_pre_ifft_ammx
            xdef    _ac3_imdct512_full_ammx

; ac3_ammx_tbl_t layout:
;    0: work_i16      (int16_t[512], 1024B)
;    4: wa_re         (int16_t[124])
;    8: wa_im         (int16_t[124])
;   12: out_off       (uint16_t[32], 8*perm0)
;   16: pre1_re_i16   (int16_t[128])
;   20: pre1_im_i16   (int16_t[128])
;   24: post1_re_i16  (int16_t[64])
;   28: post1_im_i16  (int16_t[64])
;   32: window_q31    (int32_t[256])
;   36: out_off_w     (uint16_t[32], 2*perm0)

; void ac3_imdct512_full_ammx(int32_t *data, int32_t *delay,
;                             const ac3_ammx_tbl_t *tbl);
; Single entry point: scan + pack + AMMX pre + AMMX ifft128 (s1..s4)
; + AMMX post-rotate (16x4 wide!) + exact EMAC window/overlap-add.
; Zero buf[128] stack alloc, zero intermediate C calls!
_ac3_imdct512_full_ammx:
            movem.l d2-d7/a2-a6,-(sp)
            ; 11 regs = 44B + 4B ret = 48(sp)
            ; args: 48=data, 52=delay, 56=tbl

            ; 0) Scan data[0..255] once
            movea.l 48(sp),a0
            moveq   #0,d0
            moveq   #63,d7
.fa_scan:
            move.l  (a0)+,d1
            bpl.s   .fas0
            neg.l   d1
.fas0:      or.l    d1,d0
            move.l  (a0)+,d1
            bpl.s   .fas1
            neg.l   d1
.fas1:      or.l    d1,d0
            move.l  (a0)+,d1
            bpl.s   .fas2
            neg.l   d1
.fas2:      or.l    d1,d0
            move.l  (a0)+,d1
            bpl.s   .fas3
            neg.l   d1
.fas3:      or.l    d1,d0
            dbra    d7,.fa_scan

            moveq   #0,d2
            tst.l   d0
            beq.s   .fa_sh_ok
            bfffo   d0{0:32},d1
            moveq   #21,d2              ; 31 - 10 = 21 (max_abs <= 2047)
            sub.l   d1,d2
            bpl.s   .fa_sh_ok
            moveq   #0,d2
.fa_sh_ok:
            move.l  d2,-(sp)            ; 0(sp) = shift! args +4: 52=data, 56=delay, 60=tbl

            ; 1) Pack data[2n], data[255-2n] -> ch_re/ch_im
            movea.l 52(sp),a0
            lea     1020(a0),a1
            movea.l 60(sp),a6           ; tbl
            movea.l 0(a6),a2            ; work_i16
            lea     512(a2),a3          ; ch_re
            lea     768(a2),a4          ; ch_im
            moveq   #127,d7
.fa_pack:
            move.l  (a0),d0
            addq.l  #8,a0
            asr.l   d2,d0
            move.w  d0,(a3)+
            move.l  (a1),d0
            subq.l  #8,a1
            asr.l   d2,d0
            move.w  d0,(a4)+
            dbra    d7,.fa_pack

            ; 2) AMMX 4-wide pre-rotate: ch -> c
            movea.l 0(a6),a2            ; c_re
            lea     256(a2),a3          ; c_im
            lea     512(a2),a0          ; ch_re
            lea     768(a2),a1          ; ch_im
            movea.l 16(a6),a4           ; pre1_re_i16
            movea.l 20(a6),a5           ; pre1_im_i16
            moveq   #31,d7
.fa_pre:
            load    (a0)+,e0
            load    (a1)+,e1
            load    (a4)+,e2
            load    (a5)+,e3
            pmulh   e0,e2,e4
            pmulh   e1,e3,e5
            paddw   e5,e4,e4
            paddw   e4,e4,e4
            store   e4,(a2)+
            pmulh   e1,e2,e4
            pmulh   e0,e3,e5
            psubw   e5,e4,e4
            paddw   e4,e4,e4
            store   e4,(a3)+
            dbra    d7,.fa_pre

            ; 3) ifft128 Stage 1: radix-2 (c -> ch)
            movea.l 0(a6),a0
            lea     128(a0),a1
            movea.l 4(a6),a2
            movea.l 8(a6),a3
            lea     512(a0),a4
            lea     768(a0),a5
            lea     256(a0),a6
            moveq   #15,d7
.fa_s1:
            load    (a0)+,e0
            load    (a1)+,e1
            dc.w    $fe09,$8c1d
            store   e4,(a4)+
            load    (a6)+,e0
            load    120(a6),e1
            dc.w    $fe09,$8e1d
            store   e6,(a5)+
            load    (a2)+,e0
            load    (a3)+,e1
            pmulh   e0,e7,e2
            pmulh   e1,e5,e3
            paddw   e3,e2,e2
            paddw   e2,e2,e2
            store   e2,120(a5)
            pmulh   e0,e5,e2
            pmulh   e1,e7,e3
            psubw   e3,e2,e2
            paddw   e2,e2,e2
            store   e2,120(a4)
            dbra    d7,.fa_s1

            movea.l 60(sp),a6

            ; 4) ifft128 Stage 2: radix-4 (ch -> c)
            movea.l 0(a6),a2
            lea     256(a2),a3
            lea     512(a2),a0
            lea     768(a2),a1
            movea.l 4(a6),a4
            lea     128(a4),a4
            movea.l 8(a6),a5
            lea     128(a5),a5
            moveq   #1,d4
            moveq   #3,d3
            moveq   #32,d6
            bsr.w   ac3_p4_ammx_stage

            ; 5) ifft128 Stage 3: radix-4 (c -> ch)
            movea.l 0(a6),a0
            lea     256(a0),a1
            lea     512(a0),a2
            lea     768(a0),a3
            movea.l 4(a6),a4
            lea     224(a4),a4
            movea.l 8(a6),a5
            lea     224(a5),a5
            moveq   #7,d4
            moveq   #0,d3
            moveq   #8,d6
            bsr.w   ac3_p4_ammx_stage

            ; 6) ifft128 Stage 4: radix-4 (ch -> c_re/c_im in SoA int16_t directly!)
            movea.l 0(a6),a2            ; c_re (+0, stride 2B)
            lea     256(a2),a3          ; c_im (+256)
            lea     512(a2),a0          ; ch_re (+512)
            lea     768(a2),a1          ; ch_im (+768)
            movea.l 36(a6),a4           ; out_off_w[32] (uint16_t: 2*perm0)
            moveq   #31,d7
.fa_s4:
            moveq   #0,d0
            move.w  (a4)+,d0            ; 2*perm0 (0..62)
            lea     0(a2,d0.l),a5       ; &c_re[perm0]
            move.l  a5,-(sp)
            lea     0(a3,d0.l),a5       ; &c_im[perm0]
            ; We have a5 = &c_im[perm0], (sp) = &c_re[perm0]

            ; Real: d0..d3
            move.w  (a0)+,d0
            move.w  (a0)+,d2
            move.w  (a0)+,d1
            move.w  (a0)+,d3
            move.w  d0,d4
            sub.w   d1,d4               ; t1_re
            add.w   d1,d0               ; t2_re
            move.w  d2,d5
            sub.w   d3,d5               ; t4_re
            add.w   d3,d2               ; t3_re

            movea.l (sp),a6             ; &c_re[perm0]
            move.w  d0,d1
            add.w   d2,d1
            move.w  d1,0(a6)            ; c_re[0 + p]
            sub.w   d2,d0
            move.w  d0,128(a6)          ; c_re[64 + p] (64*2 = 128)

            ; Imag: d0..d3
            move.w  (a1)+,d0
            move.w  (a1)+,d2
            move.w  (a1)+,d1
            move.w  (a1)+,d3
            move.w  d0,d6
            sub.w   d1,d6               ; t1_im
            add.w   d1,d0               ; t2_im
            move.w  d2,d1
            sub.w   d3,d1               ; t4_im
            add.w   d3,d2               ; t3_im

            move.w  d0,d3
            add.w   d2,d3
            move.w  d3,0(a5)            ; c_im[0 + p]
            sub.w   d2,d0
            move.w  d0,128(a5)          ; c_im[64 + p]

            ; out[32].re = t1_re + t4_im; out[96].re = t1_re - t4_im
            move.w  d4,d0
            add.w   d1,d0
            move.w  d0,64(a6)           ; c_re[32 + p] (32*2 = 64)
            sub.w   d1,d4
            move.w  d4,192(a6)          ; c_re[96 + p] (96*2 = 192)

            ; out[32].im = t1_im - t4_re; out[96].im = t1_im + t4_re
            move.w  d6,d0
            sub.w   d5,d0
            move.w  d0,64(a5)           ; c_im[32 + p]
            add.w   d5,d6
            move.w  d6,192(a5)          ; c_im[96 + p]

            addq.l  #4,sp
            dbra    d7,.fa_s4

            ; 7) AMMX 4-wide post-rotate: c[0..63] & reversed c[127..64] -> ch!
            ;    Store:
            ;      a_r -> ch_re[0..63]   (+512)
            ;      a_i -> ch_re[64..127] (+640)
            ;      b_r -> ch_im[0..63]   (+768)
            ;      b_i -> ch_im[64..127] (+896)
            movea.l 60(sp),a6           ; tbl
            movea.l 0(a6),a0            ; c_re[0..63]
            lea     256(a0),a1          ; c_im[0..63]
            movea.l 24(a6),a4           ; post1_re_i16[0..63]
            movea.l 28(a6),a5           ; post1_im_i16[0..63]
            lea     512(a0),a2          ; a_r dst (ch_re[0..63])
            lea     768(a0),a3          ; b_r dst (ch_im[0..63])
            moveq   #15,d7              ; 64 / 4 - 1 = 15
.fa_post:
            ; Forward half: c_re[i..i+3], c_im[i..i+3]
            load    (a0),e0             ; c_re[i]
            load    (a1),e1             ; c_im[i]
            load    (a4)+,e2            ; t_r
            load    (a5)+,e3            ; t_i

            ; a_r = t_r*re + t_i*im
            pmulh   e0,e2,e4
            pmulh   e1,e3,e5
            paddw   e5,e4,e4
            paddw   e4,e4,e4
            store   e4,(a2)             ; a_r

            ; a_i = t_i*re - t_r*im
            pmulh   e0,e3,e4
            pmulh   e1,e2,e5
            psubw   e5,e4,e4
            paddw   e4,e4,e4
            store   e4,128(a2)          ; a_i

            ; Reverse half: load c[124-i .. 127-i] and reverse 4 words!
            ; Offset from a0 (at 2*i) to &c_re[124-i]: (124 - 2*i)*2 = 248 - 4*i
            ; Easier: compute byte offset d4 = 248 - 4*i
            moveq   #15,d4
            sub.l   d7,d4               ; chunk 0..15
            lsl.l   #4,d4               ; 16*chunk = 4*(4*chunk)
            neg.l   d4
            add.l   #248,d4             ; 248 - 16*chunk
            move.w  6(a0,d4.l),d0       ; c_re[127-i]
            swap    d0
            move.w  4(a0,d4.l),d0       ; c_re[126-i]
            move.w  2(a0,d4.l),d1       ; c_re[125-i]
            swap    d1
            move.w  0(a0,d4.l),d1       ; c_re[124-i]
            movem.l d0-d1,-(sp)
            load    (sp),e0
            move.w  6(a1,d4.l),d0
            swap    d0
            move.w  4(a1,d4.l),d0
            move.w  2(a1,d4.l),d1
            swap    d1
            move.w  0(a1,d4.l),d1
            movem.l d0-d1,(sp)
            load    (sp)+,e1

            ; b_r = t_i*re + t_r*im
            pmulh   e0,e3,e4
            pmulh   e1,e2,e5
            paddw   e5,e4,e4
            paddw   e4,e4,e4
            store   e4,(a3)             ; b_r

            ; b_i = t_r*re - t_i*im
            pmulh   e0,e2,e4
            pmulh   e1,e3,e5
            psubw   e5,e4,e4
            paddw   e4,e4,e4
            store   e4,128(a3)          ; b_i

            addq.l  #8,a0
            addq.l  #8,a1
            addq.l  #8,a2
            addq.l  #8,a3
            dbra    d7,.fa_post

            ; 8) Window + overlap-add (EXACT 32-bit delay[] with EMAC!)
            move.l  (sp)+,d7            ; shift (stack restored: 48=data, 52=delay, 56=tbl)
            movea.l 56(sp),a6           ; tbl
            movea.l 0(a6),a0
            lea     512(a0),a0          ; a_r[0..63] (+128 = a_i)
            lea     256(a0),a1          ; b_r[0..63] (+128 = b_i)
            movea.l 48(sp),a2           ; data[0..255]
            movea.l 52(sp),a3           ; delay[0..255]
            movea.l 32(a6),a4           ; window_q31[0..255]
            lea     1024(a4),a5         ; &window_q31[256] (for pre-dec -(a5))
            moveq   #0,d6               ; 8*i (0, 8, ..., 504)

            dc.w    $4E7A,$081C
            dc.w    $4E7A,$081D

.fa_win:
            ; --- Even index (2*i): a_r, a_i ---
            move.w  (a0)+,d0            ; a_r
            ext.l   d0
            asl.l   d7,d0               ; back to Q30
            move.w  126(a0),d5          ; a_i (128-2 since a0+2)
            ext.l   d5
            asl.l   d7,d5
            move.l  (a4)+,d2            ; w1
            move.l  -(a5),d3            ; w2
            move.l  (a3),d1             ; delay[2*i]
            move.l  d5,(a3)+            ; delay[2*i] = a_i
            dc.w    $4C01,$2024         ; w1*dl
            dc.w    $4C00,$3024         ; + w2*a_r -> data[255-2*i]
            dc.w    $4C01,$3035         ; w2*dl
            dc.w    $4C00,$2C35         ; - w1*a_r -> data[2*i]
            dc.w    $4E7A,$481C
            dc.w    $4E7A,$581D
            move.l  d5,0(a2,d6.l)
            move.l  d6,d0
            neg.l   d0
            move.l  d4,1020(a2,d0.l)

            ; --- Odd index (2*i+1): b_r, b_i ---
            move.w  (a1)+,d0            ; b_r
            ext.l   d0
            asl.l   d7,d0
            move.w  126(a1),d5          ; b_i
            ext.l   d5
            asl.l   d7,d5
            move.l  (a4)+,d2            ; w1
            move.l  -(a5),d3            ; w2
            move.l  (a3),d1             ; delay[2*i+1]
            move.l  d5,(a3)+            ; delay[2*i+1] = b_i
            dc.w    $4C01,$3024         ; w2*dl
            dc.w    $4C00,$2024         ; + w1*b_r -> data[2*i+1]
            dc.w    $4C01,$2035         ; w1*dl
            dc.w    $4C00,$3C35         ; - w2*b_r -> data[254-2*i]
            dc.w    $4E7A,$481C
            dc.w    $4E7A,$581D
            move.l  d4,4(a2,d6.l)
            move.l  d6,d0
            neg.l   d0
            move.l  d5,1016(a2,d0.l)

            addq.l  #8,d6
            cmp.w   #512,d6
            blt.w   .fa_win

            movem.l (sp)+,d2-d7/a2-a6
            rts

; ac3_ammx_tbl_t layout:
;    0: work_i16      (int16_t[512], 1024B)
;    4: wa_re         (int16_t[124])
;    8: wa_im         (int16_t[124])
;   12: out_off       (uint16_t[32])
;   16: pre1_re_i16   (int16_t[128])
;   20: pre1_im_i16   (int16_t[128])

; void ac3_imdct512_pre_ifft_ammx(const int32_t *data, int32_t *buf,
;                                 const ac3_ammx_tbl_t *tbl);
; Fused Stage 0 (scan data[0..255]) + Stage 1 (AMMX 4-wide pre-rotate)
; + Stage 2 (AMMX 4-wide DIF 2x4x4x4 ifft128) -> buf[0..127]!
_ac3_imdct512_pre_ifft_ammx:
            movem.l d2-d7/a2-a6,-(sp)
            ; 11 regs = 44B + 4B ret = 48(sp)
            ; args: 48=data, 52=buf, 56=tbl

            ; 0) Scan data[0..255] (256 longs) once for max abs
            movea.l 48(sp),a0           ; data
            moveq   #0,d0
            moveq   #63,d7
.p_scan:
            move.l  (a0)+,d1
            bpl.s   .ps0
            neg.l   d1
.ps0:       or.l    d1,d0
            move.l  (a0)+,d1
            bpl.s   .ps1
            neg.l   d1
.ps1:       or.l    d1,d0
            move.l  (a0)+,d1
            bpl.s   .ps2
            neg.l   d1
.ps2:       or.l    d1,d0
            move.l  (a0)+,d1
            bpl.s   .ps3
            neg.l   d1
.ps3:       or.l    d1,d0
            dbra    d7,.p_scan

            moveq   #0,d2               ; shift = 0
            tst.l   d0
            beq.s   .p_shift_ok
            bfffo   d0{0:32},d1
            moveq   #21,d2              ; 31 - 10 = 21 (max_abs <= 2047)
            sub.l   d1,d2
            bpl.s   .p_shift_ok
            moveq   #0,d2
.p_shift_ok:
            move.l  d2,-(sp)            ; save shift at 0(sp) -> args +4!
            ; now: 52=data, 56=buf, 60=tbl

            ; 1) Pack data[2n], data[255-2n] into ch_re/ch_im (temp) & AMMX pre-rotate -> c_re/c_im
            movea.l 52(sp),a0           ; data[0] (walks +8)
            lea     1020(a0),a1         ; &data[255] (walks -8)
            movea.l 60(sp),a6           ; tbl
            movea.l 0(a6),a2            ; work_i16
            lea     512(a2),a3          ; temp d0 = ch_re
            lea     768(a2),a4          ; temp d1 = ch_im
            moveq   #127,d7
.p_pack:
            move.l  (a0),d0
            addq.l  #8,a0
            asr.l   d2,d0
            move.w  d0,(a3)+
            move.l  (a1),d0
            subq.l  #8,a1
            asr.l   d2,d0
            move.w  d0,(a4)+
            dbra    d7,.p_pack

            ; AMMX 4-wide pre-rotate: ch -> c (32 iterations x 4 complex)
            movea.l 0(a6),a2            ; c_re (dst)
            lea     256(a2),a3          ; c_im (dst)
            lea     512(a2),a0          ; d0 = ch_re (src)
            lea     768(a2),a1          ; d1 = ch_im (src)
            movea.l 16(a6),a4           ; pre1_re_i16
            movea.l 20(a6),a5           ; pre1_im_i16
            moveq   #31,d7
.p_rot:
            load    (a0)+,e0            ; d0 = data[2n]
            load    (a1)+,e1            ; d1 = data[255-2n]
            load    (a4)+,e2            ; t_r
            load    (a5)+,e3            ; t_i

            ; out_re = t_r*d0 + t_i*d1
            pmulh   e0,e2,e4
            pmulh   e1,e3,e5
            paddw   e5,e4,e4
            paddw   e4,e4,e4
            store   e4,(a2)+

            ; out_im = t_r*d1 - t_i*d0
            pmulh   e1,e2,e4
            pmulh   e0,e3,e5
            psubw   e5,e4,e4
            paddw   e4,e4,e4
            store   e4,(a3)+
            dbra    d7,.p_rot

            ; 2) Stage 1 of ifft128: radix-2 (l1=1, ido=64, c -> ch, wa=&tab[0])
            movea.l 0(a6),a0            ; c_re
            lea     128(a0),a1          ; c_re + 64
            movea.l 4(a6),a2            ; wa_re
            movea.l 8(a6),a3            ; wa_im
            lea     512(a0),a4          ; ch_re
            lea     768(a0),a5          ; ch_im
            lea     256(a0),a6          ; c_im
            moveq   #15,d7
.fp_s1:
            load    (a0)+,e0
            load    (a1)+,e1
            dc.w    $fe09,$8c1d
            store   e4,(a4)+

            load    (a6)+,e0
            load    120(a6),e1
            dc.w    $fe09,$8e1d
            store   e6,(a5)+

            load    (a2)+,e0
            load    (a3)+,e1
            pmulh   e0,e7,e2
            pmulh   e1,e5,e3
            paddw   e3,e2,e2
            paddw   e2,e2,e2
            store   e2,120(a5)

            pmulh   e0,e5,e2
            pmulh   e1,e7,e3
            psubw   e3,e2,e2
            paddw   e2,e2,e2
            store   e2,120(a4)
            dbra    d7,.fp_s1

            ; Reload tbl pointer in a6!
            movea.l 60(sp),a6

            ; 3) Stage 2: radix-4 (l1=2, ido=16, ch -> c, wa=&tab[64])
            movea.l 0(a6),a2
            lea     256(a2),a3
            lea     512(a2),a0
            lea     768(a2),a1
            movea.l 4(a6),a4
            lea     128(a4),a4
            movea.l 8(a6),a5
            lea     128(a5),a5
            moveq   #1,d4
            moveq   #3,d3
            moveq   #32,d6
            bsr.w   ac3_p4_ammx_stage

            ; 4) Stage 3: radix-4 (l1=8, ido=4, c -> ch, wa=&tab[112])
            movea.l 0(a6),a0
            lea     256(a0),a1
            lea     512(a0),a2
            lea     768(a0),a3
            movea.l 4(a6),a4
            lea     224(a4),a4
            movea.l 8(a6),a5
            lea     224(a5),a5
            moveq   #7,d4
            moveq   #0,d3
            moveq   #8,d6
            bsr.w   ac3_p4_ammx_stage

            ; 5) Stage 4: radix-4 (l1=32, ido=1, ch -> buf directly using out_off!)
            move.l  (sp)+,d6            ; shift (stack restored! 48=data, 52=buf, 56=tbl)
            movea.l 0(a6),a0
            lea     512(a0),a0          ; ch_re
            lea     256(a0),a1          ; ch_im
            movea.l 52(sp),a2           ; buf
            movea.l 12(a6),a3           ; out_off[32]
            moveq   #31,d7
.fp_s4:
            moveq   #0,d0
            move.w  (a3)+,d0
            lea     0(a2,d0.l),a4

            move.w  (a0)+,d0
            ext.l   d0
            move.w  (a0)+,d2
            ext.l   d2
            move.w  (a0)+,d1
            ext.l   d1
            move.w  (a0)+,d3
            ext.l   d3

            move.l  d0,d4
            sub.l   d1,d4
            add.l   d1,d0
            move.l  d2,d5
            sub.l   d3,d5
            add.l   d3,d2

            move.l  d0,d1
            add.l   d2,d1
            asl.l   d6,d1
            move.l  d1,0(a4)
            sub.l   d2,d0
            asl.l   d6,d0
            move.l  d0,512(a4)

            movea.l d4,a5
            move.l  d5,-(sp)

            move.w  (a1)+,d0
            ext.l   d0
            move.w  (a1)+,d2
            ext.l   d2
            move.w  (a1)+,d1
            ext.l   d1
            move.w  (a1)+,d3
            ext.l   d3

            move.l  d0,d4
            sub.l   d1,d4
            add.l   d1,d0
            move.l  d2,d5
            sub.l   d3,d5
            add.l   d3,d2

            move.l  d0,d1
            add.l   d2,d1
            asl.l   d6,d1
            move.l  d1,4(a4)
            sub.l   d2,d0
            asl.l   d6,d0
            move.l  d0,516(a4)

            move.l  a5,d0
            move.l  d0,d1
            add.l   d5,d1
            asl.l   d6,d1
            move.l  d1,256(a4)
            sub.l   d5,d0
            asl.l   d6,d0
            move.l  d0,768(a4)

            move.l  (sp)+,d5
            move.l  d4,d0
            sub.l   d5,d0
            asl.l   d6,d0
            move.l  d0,260(a4)
            add.l   d5,d4
            asl.l   d6,d4
            move.l  d4,772(a4)

            dbra    d7,.fp_s4

            movem.l (sp)+,d2-d7/a2-a6
            rts

; void ac3_ifft128_ammx(int32_t *buf, int16_t *work_i16,
;                       const int16_t *wa_re, const int16_t *wa_im,
;                       const uint16_t *out_off);
_ac3_ifft128_ammx:
            movem.l d2-d7/a2-a6,-(sp)
            ; 11 regs = 44B + 4B ret = 48(sp)
            ; args: 48=buf, 52=work, 56=wa_re, 60=wa_im, 64=out_off

            ; 1) Scan buf[0..127] (256 longs) for max abs -> dynamic block shift
            movea.l 48(sp),a0
            moveq   #0,d0
            moveq   #63,d7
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

            moveq   #0,d2               ; shift = 0
            tst.l   d0
            beq.s   .shift_ok
            bfffo   d0{0:32},d1         ; leading zeros (0..31)
            moveq   #20,d2              ; 31 - 11 = 20 (max_abs >> shift <= 4095, 8x headroom)
            sub.l   d1,d2
            bpl.s   .shift_ok
            moveq   #0,d2
.shift_ok:
            move.l  d2,-(sp)            ; save shift at 0(sp) -> args shifted +4!
            ; now: 52=buf, 56=work, 60=wa_re, 64=wa_im, 68=out_off

            ; 2) Pack buf -> c_re (+0), c_im (+256)
            movea.l 52(sp),a0
            movea.l 56(sp),a1           ; c_re
            lea     256(a1),a2          ; c_im
            moveq   #127,d7
.pack_loop:
            move.l  (a0)+,d0
            asr.l   d2,d0
            move.w  d0,(a1)+
            move.l  (a0)+,d0
            asr.l   d2,d0
            move.w  d0,(a2)+
            dbra    d7,.pack_loop

            ; 3) Stage 1: radix-2 (l1=1, ido=64, c -> ch, wa=&tab[0])
            movea.l 56(sp),a0           ; c_re
            lea     128(a0),a1          ; c_re + 64
            movea.l 60(sp),a2           ; wa_re
            movea.l 64(sp),a3           ; wa_im
            lea     512(a0),a4          ; ch_re
            lea     768(a0),a5          ; ch_im
            lea     256(a0),a6          ; c_im
            moveq   #15,d7              ; 64 / 4 - 1 = 15
.s1_loop:
            load    (a0)+,e0            ; cc0_re
            load    (a1)+,e1            ; cc1_re
            dc.w    $fe09,$8c1d         ; e4=ch0_re, e5=t2_re
            store   e4,(a4)+

            load    (a6)+,e0            ; cc0_im
            load    120(a6),e1          ; cc1_im (128 - 8 = 120)
            dc.w    $fe09,$8e1d         ; e6=ch0_im, e7=t2_im
            store   e6,(a5)+

            load    (a2)+,e0            ; wa_re
            load    (a3)+,e1            ; wa_im
            pmulh   e0,e7,e2            ; t2_im * wa_re
            pmulh   e1,e5,e3            ; t2_re * wa_im
            paddw   e3,e2,e2
            paddw   e2,e2,e2
            store   e2,120(a5)          ; ch1_im (a5 already +8, 128-8=120)

            pmulh   e0,e5,e2            ; t2_re * wa_re
            pmulh   e1,e7,e3            ; t2_im * wa_im
            psubw   e3,e2,e2
            paddw   e2,e2,e2
            store   e2,120(a4)          ; ch1_re
            dbra    d7,.s1_loop

            ; 4) Stage 2: radix-4 (l1=2, ido=16, ch -> c, wa=&tab[64])
            movea.l 56(sp),a2           ; c_re (dst)
            lea     256(a2),a3          ; c_im (dst)
            lea     512(a2),a0          ; ch_re (src)
            lea     768(a2),a1          ; ch_im (src)
            movea.l 60(sp),a4
            lea     128(a4),a4          ; wa_re + 64*2
            movea.l 64(sp),a5
            lea     128(a5),a5          ; wa_im + 64*2
            moveq   #1,d4               ; l1 - 1 = 1
            moveq   #3,d3               ; ido/4 - 1 = 3
            moveq   #32,d6              ; ido_bytes = 16 * 2
            bsr.w   ac3_p4_ammx_stage

            ; 5) Stage 3: radix-4 (l1=8, ido=4, c -> ch, wa=&tab[112])
            movea.l 56(sp),a0           ; c_re (src)
            lea     256(a0),a1          ; c_im (src)
            lea     512(a0),a2          ; ch_re (dst)
            lea     768(a0),a3          ; ch_im (dst)
            movea.l 60(sp),a4
            lea     224(a4),a4          ; wa_re + 112*2
            movea.l 64(sp),a5
            lea     224(a5),a5          ; wa_im + 112*2
            moveq   #7,d4               ; l1 - 1 = 7
            moveq   #0,d3               ; ido/4 - 1 = 0
            moveq   #8,d6               ; ido_bytes = 4 * 2
            bsr.w   ac3_p4_ammx_stage

            ; 6) Stage 4: radix-4 (l1=32, ido=1, ch -> buf directly using out_off[k]!)
            move.l  (sp)+,d6            ; shift (stack restored!)
            ; args: 48=buf, 52=work, 56=wa_re, 60=wa_im, 64=out_off
            movea.l 52(sp),a0
            lea     512(a0),a0          ; ch_re
            lea     256(a0),a1          ; ch_im
            movea.l 48(sp),a2           ; buf (base)
            movea.l 64(sp),a3           ; out_off[32] (uint16_t byte offsets)
            moveq   #31,d7

.s4_loop:
            moveq   #0,d0
            move.w  (a3)+,d0            ; byte offset into buf[0..31]
            lea     0(a2,d0.l),a4       ; &buf[perm0(k)]

            ; Real part: a0..a3
            move.w  (a0)+,d0
            ext.l   d0
            move.w  (a0)+,d2
            ext.l   d2
            move.w  (a0)+,d1
            ext.l   d1
            move.w  (a0)+,d3
            ext.l   d3

            move.l  d0,d4
            sub.l   d1,d4               ; t1_re = a0 - a2
            add.l   d1,d0               ; t2_re = a0 + a2
            move.l  d2,d5
            sub.l   d3,d5               ; t4_re = a1 - a3
            add.l   d3,d2               ; t3_re = a1 + a3

            move.l  d0,d1
            add.l   d2,d1
            asl.l   d6,d1
            move.l  d1,0(a4)            ; out[0].re
            sub.l   d2,d0
            asl.l   d6,d0
            move.l  d0,512(a4)          ; out[64].re (64*8 = 512)

            movea.l d4,a5               ; save t1_re
            move.l  d5,-(sp)            ; save t4_re

            ; Imag part: a0..a3
            move.w  (a1)+,d0
            ext.l   d0
            move.w  (a1)+,d2
            ext.l   d2
            move.w  (a1)+,d1
            ext.l   d1
            move.w  (a1)+,d3
            ext.l   d3

            move.l  d0,d4
            sub.l   d1,d4               ; t1_im = a0 - a2
            add.l   d1,d0               ; t2_im = a0 + a2
            move.l  d2,d5
            sub.l   d3,d5               ; t4_im = a1 - a3
            add.l   d3,d2               ; t3_im = a1 + a3

            move.l  d0,d1
            add.l   d2,d1
            asl.l   d6,d1
            move.l  d1,4(a4)            ; out[0].im
            sub.l   d2,d0
            asl.l   d6,d0
            move.l  d0,516(a4)          ; out[64].im

            ; out[32].re = t1_re + t4_im; out[96].re = t1_re - t4_im
            move.l  a5,d0
            move.l  d0,d1
            add.l   d5,d1
            asl.l   d6,d1
            move.l  d1,256(a4)          ; out[32].re (32*8 = 256)
            sub.l   d5,d0
            asl.l   d6,d0
            move.l  d0,768(a4)          ; out[96].re (96*8 = 768)

            ; out[32].im = t1_im - t4_re; out[96].im = t1_im + t4_re
            move.l  (sp)+,d5            ; t4_re
            move.l  d4,d0
            sub.l   d5,d0
            asl.l   d6,d0
            move.l  d0,260(a4)          ; out[32].im
            add.l   d5,d4
            asl.l   d6,d4
            move.l  d4,772(a4)          ; out[96].im

            dbra    d7,.s4_loop

            movem.l (sp)+,d2-d7/a2-a6
            rts


; Shared AMMX 4-wide Radix-4 stage helper for N=128
; Inputs: a0=src_re, a1=src_im, a2=dst_re, a3=dst_im, a4=wa_re, a5=wa_im
;         d6=ido*2, d4=l1-1, d3=ido/4-1
ac3_p4_ammx_stage:
            move.l  d6,d7
            add.l   d7,d7               ; 2 * ido_bytes
            move.l  d6,d5
            add.l   d7,d5               ; 3 * ido_bytes
            move.l  a5,-(sp)            ; 4(sp) = wa_im_base
            move.l  a4,-(sp)            ; 0(sp) = wa_re_base

.p4_k:
            movea.l 0(sp),a4
            movea.l 4(sp),a5
            move.l  d3,d2               ; i = ido/4 - 1
.p4_i:
            ; Real butterfly
            load    (a0),e0             ; a0_re
            load    (a0,d7.l),e1        ; a2_re
            dc.w    $fe09,$8c1d         ; e4=t2_re, e5=t1_re
            load    (a0,d6.l),e0        ; a1_re
            load    (a0,d5.l),e1        ; a3_re
            dc.w    $fe09,$8e1d         ; e6=t3_re, e7=t4_re
            paddw   e6,e4,e8            ; out0_re = t2_re + t3_re
            store   e8,(a2)
            psubw   e6,e4,e8            ; e8 = c3_re = t2_re - t3_re
            por     e5,e5,e9            ; e9 = t1_re
            por     e7,e7,e10           ; e10 = t4_re

            ; Imag butterfly
            load    (a1),e0             ; a0_im
            load    (a1,d7.l),e1        ; a2_im
            dc.w    $fe09,$8c1d         ; e4=t2_im, e5=t1_im
            load    (a1,d6.l),e0        ; a1_im
            load    (a1,d5.l),e1        ; a3_im
            dc.w    $fe09,$8e1d         ; e6=t3_im, e7=t4_im
            paddw   e7,e9,e11           ; e11 = c2_re = t1_re + t4_im
            psubw   e7,e9,e12           ; e12 = c4_re = t1_re - t4_im
            paddw   e6,e4,e0
            store   e0,(a3)             ; out0_im = t2_im + t3_im
            psubw   e6,e4,e13           ; e13 = c3_im = t2_im - t3_im
            psubw   e10,e5,e14          ; e14 = c2_im = t1_im - t4_re
            paddw   e10,e5,e15          ; e15 = c4_im = t1_im + t4_re

            ; out1 = (c2_re, c2_im) * w1
            load    (a4),e0
            load    (a5),e1
            pmulh   e0,e14,e2
            pmulh   e1,e11,e3
            paddw   e3,e2,e2
            paddw   e2,e2,e2
            store   e2,(a3,d6.l)
            pmulh   e0,e11,e2
            pmulh   e1,e14,e3
            psubw   e3,e2,e2
            paddw   e2,e2,e2
            store   e2,(a2,d6.l)

            ; out2 = (c3_re, c3_im) * w2
            load    (a4,d6.l),e0
            load    (a5,d6.l),e1
            pmulh   e0,e13,e2
            pmulh   e1,e8,e3
            paddw   e3,e2,e2
            paddw   e2,e2,e2
            store   e2,(a3,d7.l)
            pmulh   e0,e8,e2
            pmulh   e1,e13,e3
            psubw   e3,e2,e2
            paddw   e2,e2,e2
            store   e2,(a2,d7.l)

            ; out3 = (c4_re, c4_im) * w3
            load    (a4,d7.l),e0
            load    (a5,d7.l),e1
            pmulh   e0,e15,e2
            pmulh   e1,e12,e3
            paddw   e3,e2,e2
            paddw   e2,e2,e2
            store   e2,(a3,d5.l)
            pmulh   e0,e12,e2
            pmulh   e1,e15,e3
            psubw   e3,e2,e2
            paddw   e2,e2,e2
            store   e2,(a2,d5.l)

            addq.l  #8,a0
            addq.l  #8,a1
            addq.l  #8,a2
            addq.l  #8,a3
            addq.l  #8,a4
            addq.l  #8,a5
            dbra    d2,.p4_i

            adda.l  d5,a0               ; skip 3*ido_bytes
            adda.l  d5,a1
            adda.l  d5,a2
            adda.l  d5,a3
            dbra    d4,.p4_k

            addq.l  #8,sp
            rts
