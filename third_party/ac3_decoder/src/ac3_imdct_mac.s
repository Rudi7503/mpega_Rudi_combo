; ac3_imdct_mac.s
; Complete self-contained 68080 EMAC implementation of liba52 a52_imdct_512()
; Single entry point: ZERO nested C calls, ZERO inner movem.l saves/restores!
; vasmm68k_mot -Fhunk -m68080 -opt-speed
;
; ac3_imdct_tbl_t offsets:
;    0: pre1_q31      (complex_t[128])
;    4: post1_q31     (complex_t[64])
;    8: window_q31    (int32_t[256])
;   12: roots16_q31   (int32_t[3])
;   16: roots32_q31   (int32_t[7])
;   20: roots64_q31   (int32_t[15])
;   24: roots128_q31  (int32_t[31])
;   28: fftorder      (uint8_t[128])
;   32: pre2_q31      (complex_t[64])
;   36: post2_q31     (complex_t[32])

            section code,code

            xdef    _ac3_imdct512_full_mac
            xdef    _ac3_imdct256_full_mac
            xdef    _ac3_imdct512_pre_nat_mac
            xdef    _ac3_imdct512_post_mac
            xdef    _ac3_ifft_pass_mac

; ------------------------------------------------------------------
; Internal macro: ifft2 on (a0) (16 bytes = 2 complex_t)
; Clobbers d0-d3
; ------------------------------------------------------------------
IFFT2       MACRO
            move.l  (\1),d0             ; r0
            move.l  4(\1),d1            ; i0
            move.l  8(\1),d2            ; r1
            move.l  12(\1),d3           ; i1
            add.l   d2,(\1)             ; r0 += r1
            add.l   d3,4(\1)            ; i0 += i1
            sub.l   d2,d0
            move.l  d0,8(\1)            ; r1 = r0 - r1
            sub.l   d3,d1
            move.l  d1,12(\1)           ; i1 = i0 - i1
            ENDM

; ------------------------------------------------------------------
; Internal subroutine: ifft4 at a0 (32 bytes = 4 complex_t)
; Clobbers d0-d7
; ------------------------------------------------------------------
ac3_ifft4_int:
            move.l  0(a0),d0            ; b0.r
            move.l  8(a0),d1            ; b1.r
            move.l  d0,d4
            add.l   d1,d4               ; t1 = b0.r + b1.r
            sub.l   d1,d0               ; t5 = b0.r - b1.r

            move.l  24(a0),d1           ; b3.r
            move.l  16(a0),d2           ; b2.r
            move.l  d1,d5
            add.l   d2,d5               ; t2 = b3.r + b2.r
            sub.l   d2,d1               ; t8 = b3.r - b2.r

            move.l  d4,d2
            add.l   d5,d2
            move.l  d2,0(a0)            ; b0.r = t1 + t2
            sub.l   d5,d4
            move.l  d4,16(a0)           ; b2.r = t1 - t2

            move.l  4(a0),d2            ; b0.i
            move.l  12(a0),d3           ; b1.i
            move.l  d2,d4
            add.l   d3,d4               ; t3 = b0.i + b1.i
            sub.l   d3,d2               ; t6 = b0.i - b1.i

            move.l  20(a0),d3           ; b2.i
            move.l  28(a0),d5           ; b3.i
            move.l  d3,d6
            add.l   d5,d6               ; t4 = b2.i + b3.i
            sub.l   d5,d3               ; t7 = b2.i - b3.i

            move.l  d4,d5
            add.l   d6,d5
            move.l  d5,4(a0)            ; b0.i = t3 + t4
            sub.l   d6,d4
            move.l  d4,20(a0)           ; b2.i = t3 - t4

            move.l  d0,d4
            add.l   d3,d4
            move.l  d4,8(a0)            ; b1.r = t5 + t7
            sub.l   d3,d0
            move.l  d0,24(a0)           ; b3.r = t5 - t7

            move.l  d2,d4
            add.l   d1,d4
            move.l  d4,12(a0)           ; b1.i = t6 + t8
            sub.l   d1,d2
            move.l  d2,28(a0)           ; b3.i = t6 - t8
            rts

; ------------------------------------------------------------------
; Internal subroutine: ifft8 at a0 (64 bytes = 8 complex_t)
; Expects a6 = tbl (uses roots16_q31[1] at 12(a6)->+4)
; Clobbers d0-d7, a1
; ------------------------------------------------------------------
ac3_ifft8_int:
            bsr.s   ac3_ifft4_int
            lea     32(a0),a1
            IFFT2   a1
            lea     48(a0),a1
            IFFT2   a1

            ; BUTTERFLY_ZERO(buf[0], buf[2], buf[4], buf[6])
            move.l  32(a0),d0           ; a2.r
            move.l  36(a0),d1           ; a2.i
            move.l  48(a0),d2           ; a3.r
            move.l  52(a0),d3           ; a3.i
            move.l  d0,d4
            add.l   d2,d4               ; t1 = a2.r + a3.r
            move.l  d1,d5
            add.l   d3,d5               ; t2 = a2.i + a3.i
            sub.l   d3,d1               ; t3 = a2.i - a3.i
            sub.l   d0,d2               ; t4 = a3.r - a2.r

            move.l  0(a0),d0
            move.l  d0,d6
            sub.l   d4,d6
            move.l  d6,32(a0)
            add.l   d4,d0
            move.l  d0,0(a0)

            move.l  4(a0),d0
            move.l  d0,d6
            sub.l   d5,d6
            move.l  d6,36(a0)
            add.l   d5,d0
            move.l  d0,4(a0)

            move.l  16(a0),d0
            move.l  d0,d6
            sub.l   d1,d6
            move.l  d6,48(a0)
            add.l   d1,d0
            move.l  d0,16(a0)

            move.l  20(a0),d0
            move.l  d0,d6
            sub.l   d2,d6
            move.l  d6,52(a0)
            add.l   d2,d0
            move.l  d0,20(a0)

            ; BUTTERFLY_HALF(buf[1], buf[3], buf[5], buf[7], roots16_q31[1])
            movea.l 12(a6),a1
            move.l  4(a1),d2            ; w = roots16_q31[1] (Q31)

            move.l  40(a0),d0           ; a2.r
            move.l  44(a0),d1           ; a2.i
            move.l  d0,d4
            add.l   d1,d4               ; a2.r + a2.i
            sub.l   d0,d1               ; a2.i - a2.r

            dc.w    $4C04,$2024         ; maac d4,d2,acc0 -> t5
            dc.w    $4C01,$2035         ; maac d1,d2,acc1 -> t6
            dc.w    $4E7A,$481C         ; d4 = t5
            dc.w    $4E7A,$581D         ; d5 = t6

            move.l  56(a0),d0           ; a3.r
            move.l  60(a0),d1           ; a3.i
            move.l  d0,d6
            sub.l   d1,d6               ; a3.r - a3.i
            add.l   d0,d1               ; a3.i + a3.r

            dc.w    $4C06,$2024         ; maac d6,d2,acc0 -> t7
            dc.w    $4C01,$2035         ; maac d1,d2,acc1 -> t8
            dc.w    $4E7A,$081C         ; d0 = t7
            dc.w    $4E7A,$681D         ; d6 = t8

            move.l  d4,d1
            add.l   d0,d1               ; t1 = t5 + t7
            sub.l   d4,d0               ; t4 = t7 - t5
            move.l  d5,d2
            add.l   d6,d2               ; t2 = t6 + t8
            move.l  d5,d3
            sub.l   d6,d3               ; t3 = t6 - t8

            move.l  8(a0),d4
            move.l  d4,d6
            sub.l   d1,d6
            move.l  d6,40(a0)
            add.l   d1,d4
            move.l  d4,8(a0)

            move.l  12(a0),d4
            move.l  d4,d6
            sub.l   d2,d6
            move.l  d6,44(a0)
            add.l   d2,d4
            move.l  d4,12(a0)

            move.l  24(a0),d4
            move.l  d4,d6
            sub.l   d3,d6
            move.l  d6,56(a0)
            add.l   d3,d4
            move.l  d4,24(a0)

            move.l  28(a0),d4
            move.l  d4,d6
            sub.l   d0,d6
            move.l  d6,60(a0)
            add.l   d0,d4
            move.l  d4,28(a0)
            rts

; ------------------------------------------------------------------
; Internal fast ifft_pass (NO movem.l! Caller preserves a0)
; Input: a0 = buf, a4 = weight_q31, d7 = n
; Clobbers: d0-d7, a1-a5
; ------------------------------------------------------------------
ac3_ifft_pass_int:
            move.l  d7,d0
            lsl.l   #3,d0               ; n * 8
            lea     (a0,d0.l),a1        ; buf1
            lea     (a1,d0.l),a2        ; buf2
            lea     (a2,d0.l),a3        ; buf3

            ; BUTTERFLY_ZERO(buf0[0], buf1[0], buf2[0], buf3[0])
            move.l  (a2)+,d0
            move.l  (a2)+,d1
            move.l  (a3)+,d2
            move.l  (a3)+,d3
            move.l  d0,d4
            add.l   d2,d4
            move.l  d1,d5
            add.l   d3,d5
            sub.l   d3,d1
            sub.l   d0,d2

            move.l  (a0),d0
            move.l  4(a0),d3
            move.l  d0,d6
            sub.l   d4,d6
            move.l  d6,-8(a2)
            add.l   d4,d0
            move.l  d0,(a0)+
            move.l  d3,d6
            sub.l   d5,d6
            move.l  d6,-4(a2)
            add.l   d5,d3
            move.l  d3,(a0)+

            move.l  (a1),d0
            move.l  4(a1),d3
            move.l  d0,d6
            sub.l   d1,d6
            move.l  d6,-8(a3)
            add.l   d1,d0
            move.l  d0,(a1)+
            move.l  d3,d6
            sub.l   d2,d6
            move.l  d6,-4(a3)
            add.l   d2,d3
            move.l  d3,(a1)+

            subq.l  #1,d7
            ble.s   .ipf_done
            move.l  d7,d0
            lsl.l   #2,d0
            lea     (a4,d0.l),a5        ; &weight[n-1] (for pre-dec -(a5))
            subq.l  #1,d7

.ipf_loop:
            move.l  (a4)+,d2            ; wr
            move.l  -(a5),d3            ; wi

            move.l  (a2),d0
            move.l  4(a2),d1
            dc.w    $4C00,$2024         ; maac d0,d2,acc0
            dc.w    $4C01,$3024         ; maac d1,d3,acc0
            dc.w    $4C01,$2035         ; maac d1,d2,acc1
            dc.w    $4C00,$3C35         ; msac d0,d3,acc1
            dc.w    $4E7A,$481C         ; d4 = tmp5
            dc.w    $4E7A,$581D         ; d5 = tmp6

            move.l  4(a3),d0
            move.l  (a3),d1
            dc.w    $4C00,$2024         ; maac d0,d2,acc0
            dc.w    $4C01,$3024         ; maac d1,d3,acc0
            dc.w    $4C01,$2035         ; maac d1,d2,acc1
            dc.w    $4C00,$3C35         ; msac d0,d3,acc1
            dc.w    $4E7A,$681C         ; d6 = tmp8
            dc.w    $4E7A,$081D         ; d0 = tmp7

            move.l  d4,d1
            add.l   d0,d1               ; tmp1
            sub.l   d4,d0               ; tmp4
            move.l  d5,d2
            add.l   d6,d2               ; tmp2
            move.l  d5,d3
            sub.l   d6,d3               ; tmp3

            move.l  (a0),d4
            move.l  4(a0),d5
            move.l  d4,d6
            sub.l   d1,d6
            move.l  d6,(a2)+
            add.l   d1,d4
            move.l  d4,(a0)+
            move.l  d5,d6
            sub.l   d2,d6
            move.l  d6,(a2)+
            add.l   d2,d5
            move.l  d5,(a0)+

            move.l  (a1),d4
            move.l  4(a1),d5
            move.l  d4,d6
            sub.l   d3,d6
            move.l  d6,(a3)+
            add.l   d3,d4
            move.l  d4,(a1)+
            move.l  d5,d6
            sub.l   d0,d6
            move.l  d6,(a3)+
            add.l   d0,d5
            move.l  d5,(a1)+

            dbra.l  d7,.ipf_loop
.ipf_done:
            rts

; ------------------------------------------------------------------
; Internal ifft16 at a0 (saves only a0)
; ------------------------------------------------------------------
ac3_ifft16_int:
            move.l  a0,-(sp)
            bsr.w   ac3_ifft8_int
            movea.l (sp),a0
            lea     64(a0),a0
            bsr.w   ac3_ifft4_int
            movea.l (sp),a0
            lea     96(a0),a0
            bsr.w   ac3_ifft4_int
            movea.l (sp)+,a0
            movea.l 12(a6),a4           ; roots16_q31
            moveq   #4,d7
            bra.w   ac3_ifft_pass_int

; ------------------------------------------------------------------
; Internal ifft32 at a0 (saves only a0)
; ------------------------------------------------------------------
ac3_ifft32_int:
            move.l  a0,-(sp)
            bsr.s   ac3_ifft16_int
            movea.l (sp),a0
            lea     128(a0),a0
            bsr.w   ac3_ifft8_int
            movea.l (sp),a0
            lea     192(a0),a0
            bsr.w   ac3_ifft8_int
            movea.l (sp)+,a0
            movea.l 16(a6),a4           ; roots32_q31
            moveq   #8,d7
            bra.w   ac3_ifft_pass_int

; ------------------------------------------------------------------
; Public: void ac3_ifft_pass_mac(int32_t *buf, const int32_t *weight_q31, int32_t n)
; (Kept for a52_imdct_256 compatibility)
; ------------------------------------------------------------------
_ac3_ifft_pass_mac:
            movem.l d2-d7/a2-a5,-(sp)
            movea.l 44(sp),a0
            movea.l 48(sp),a4
            move.l  52(sp),d7
            dc.w    $4E7A,$081C
            dc.w    $4E7A,$081D
            bsr.w   ac3_ifft_pass_int
            movem.l (sp)+,d2-d7/a2-a5
            rts

; ------------------------------------------------------------------
; Public: void ac3_imdct512_full_mac(int32_t *data, int32_t *delay,
;                                    const ac3_imdct_tbl_t *tbl,
;                                    int32_t *buf128)
; ------------------------------------------------------------------
_ac3_imdct512_full_mac:
            movem.l d2-d7/a2-a6,-(sp)
            ; 11 regs = 44B + 4B ret = 48(sp)
            movea.l 48(sp),a0           ; data
            movea.l 56(sp),a6           ; tbl
            movea.l 60(sp),a1           ; buf[128] (1024B scratch)

            ; --- Stage 1: pre-rotate ---
            movea.l 0(a6),a2            ; pre1_q31
            movea.l 28(a6),a3           ; fftorder
            lea     1020(a0),a4         ; &data[255]
            moveq   #127,d5

            dc.w    $4E7A,$081C         ; clear ACC0
            dc.w    $4E7A,$081D         ; clear ACC1

.pre_loop:
            moveq   #0,d4
            move.b  (a3)+,d4
            lsl.l   #2,d4
            move.l  (a0,d4.l),d0
            neg.l   d4
            move.l  (a4,d4.l),d1
            move.l  (a2)+,d2
            move.l  (a2)+,d3
            dc.w    $4C00,$2024         ; maac d0,d2,acc0
            dc.w    $4C01,$3024         ; maac d1,d3,acc0
            dc.w    $4C01,$2035         ; maac d1,d2,acc1
            dc.w    $4C00,$3C35         ; msac d0,d3,acc1
            dc.w    $4E7A,$081C
            dc.w    $4E7A,$181D
            move.l  d0,(a1)+
            move.l  d1,(a1)+
            dbra.l  d5,.pre_loop

            ; --- Stage 2: inline ifft128(buf) ---
            movea.l 60(sp),a0           ; buf
            bsr.w   ac3_ifft32_int
            movea.l 60(sp),a0
            lea     256(a0),a0
            bsr.w   ac3_ifft16_int
            movea.l 60(sp),a0
            lea     384(a0),a0
            bsr.w   ac3_ifft16_int
            movea.l 60(sp),a0
            movea.l 20(a6),a4           ; roots64_q31
            moveq   #16,d7
            bsr.w   ac3_ifft_pass_int

            movea.l 60(sp),a0
            lea     512(a0),a0
            bsr.w   ac3_ifft32_int
            movea.l 60(sp),a0
            lea     768(a0),a0
            bsr.w   ac3_ifft32_int
            movea.l 60(sp),a0
            movea.l 24(a6),a4           ; roots128_q31
            moveq   #32,d7
            bsr.w   ac3_ifft_pass_int

            ; --- Stage 3: post-rotate + window/overlap-add ---
            movea.l 60(sp),a0           ; buf[0]
            lea     1016(a0),a1         ; &buf[127]
            movea.l 48(sp),a2           ; data
            movea.l 52(sp),a3           ; delay
            movea.l 4(a6),a4            ; post1_q31
            movea.l 8(a6),a5            ; window_q31 (walks forward)
            lea     1024(a5),a6         ; &window_q31[256] (for pre-dec -(a6))
            moveq   #0,d7               ; byte offset 8*i (0, 8, 16, ..., 504)

.post_loop:
            move.l  (a4)+,d2            ; t_r
            move.l  (a4)+,d3            ; t_i

            move.l  (a0)+,d1            ; buf[i].real
            move.l  (a0)+,d0            ; buf[i].imag
            dc.w    $4C01,$2024         ; maac d1,d2,acc0
            dc.w    $4C00,$3024         ; maac d0,d3,acc0
            dc.w    $4C01,$3035         ; maac d1,d3,acc1
            dc.w    $4C00,$2C35         ; msac d0,d2,acc1
            dc.w    $4E7A,$481C         ; d4 = a_r
            dc.w    $4E7A,$581D         ; d5 = a_i

            move.l  (a1),d1             ; buf[127-i].real
            move.l  4(a1),d0            ; buf[127-i].imag
            subq.l  #8,a1
            dc.w    $4C01,$3024         ; maac d1,d3,acc0
            dc.w    $4C00,$2024         ; maac d0,d2,acc0
            dc.w    $4C01,$2035         ; maac d1,d2,acc1
            dc.w    $4C00,$3C35         ; msac d0,d3,acc1
            dc.w    $4E7A,$681C         ; d6 = b_r
            move.l  d6,-(sp)            ; save b_r
            dc.w    $4E7A,$681D         ; d6 = b_i

            ; Window 0: w1=window[2*i], w2=window[255-2*i]
            move.l  (a5)+,d2            ; w1
            move.l  -(a6),d3            ; w2
            move.l  (a3),d1             ; delay[2*i]
            move.l  d5,(a3)+            ; delay[2*i] = a_i
            move.l  d4,d0               ; a_r
            dc.w    $4C01,$2024         ; maac d1,d2,acc0
            dc.w    $4C00,$3024         ; maac d0,d3,acc0
            dc.w    $4C01,$3035         ; maac d1,d3,acc1
            dc.w    $4C00,$2C35         ; msac d0,d2,acc1
            dc.w    $4E7A,$481C         ; d4 = data[255-2*i]
            dc.w    $4E7A,$581D         ; d5 = data[2*i]

            move.l  d5,0(a2,d7.l)       ; data[2*i]
            move.l  d7,d0
            neg.l   d0
            move.l  d4,1020(a2,d0.l)    ; data[255-2*i]

            ; Window 1: w1=window[2*i+1], w2=window[254-2*i]
            move.l  (a5)+,d2            ; w1
            move.l  -(a6),d3            ; w2
            move.l  (a3),d1             ; delay[2*i+1]
            move.l  d6,(a3)+            ; delay[2*i+1] = b_i
            move.l  (sp)+,d0            ; b_r
            dc.w    $4C01,$3024         ; maac d1,d3,acc0
            dc.w    $4C00,$2024         ; maac d0,d2,acc0
            dc.w    $4C01,$2035         ; maac d1,d2,acc1
            dc.w    $4C00,$3C35         ; msac d0,d3,acc1
            dc.w    $4E7A,$481C         ; d4 = data[2*i+1]
            dc.w    $4E7A,$581D         ; d5 = data[254-2*i]

            move.l  d4,4(a2,d7.l)       ; data[2*i+1]
            move.l  d7,d0
            neg.l   d0
            move.l  d5,1016(a2,d0.l)    ; data[254-2*i]

            addq.l  #8,d7
            cmp.w   #512,d7
            blt.w   .post_loop

            movem.l (sp)+,d2-d7/a2-a6
            rts

; ------------------------------------------------------------------
; Internal ifft64 at a0 (512 bytes = 64 complex_t)
; Uses a6 = tbl (roots64_q31 at 20(a6))
; ------------------------------------------------------------------
ac3_ifft64_int:
            move.l  a0,-(sp)
            bsr.w   ac3_ifft32_int
            movea.l (sp),a0
            lea     256(a0),a0
            bsr.w   ac3_ifft16_int
            movea.l (sp),a0
            lea     384(a0),a0
            bsr.w   ac3_ifft16_int
            movea.l (sp)+,a0
            movea.l 20(a6),a4           ; roots64_q31
            moveq   #16,d7
            bra.w   ac3_ifft_pass_int

; ------------------------------------------------------------------
; Public: void ac3_imdct256_full_mac(int32_t *data, int32_t *delay,
;                                    const ac3_imdct_tbl_t *tbl,
;                                    int32_t *buf1_64, int32_t *buf2_64)
; ------------------------------------------------------------------
_ac3_imdct256_full_mac:
            movem.l d2-d7/a2-a6,-(sp)
            ; 11 regs = 44B + 4B ret = 48(sp)
            ; 48: data, 52: delay, 56: tbl, 60: buf1, 64: buf2
            movea.l 48(sp),a0           ; data
            movea.l 56(sp),a6           ; tbl
            movea.l 60(sp),a1           ; buf1
            movea.l 64(sp),a5           ; buf2

            ; --- Stage 1: pre-rotate (i = 0..63) ---
            movea.l 32(a6),a2           ; pre2_q31
            movea.l 28(a6),a3           ; fftorder
            lea     1016(a0),a4         ; &data[254]
            moveq   #63,d5

            dc.w    $4E7A,$081C         ; clear ACC0
            dc.w    $4E7A,$081D         ; clear ACC1

.pre2_loop:
            moveq   #0,d4
            move.b  (a3)+,d4            ; k
            lsl.l   #2,d4               ; k*4
            move.l  (a2)+,d2            ; t_r
            move.l  (a2)+,d3            ; t_i

            ; buf1[i] = BUTTERFLY_0(t_r, t_i, data[k], data[254-k])
            move.l  (a0,d4.l),d0        ; data[k]
            move.l  d4,d1
            neg.l   d1
            move.l  (a4,d1.l),d1        ; data[254-k]
            dc.w    $4C00,$2024         ; maac d0,d2,acc0
            dc.w    $4C01,$3024         ; maac d1,d3,acc0
            dc.w    $4C01,$2035         ; maac d1,d2,acc1
            dc.w    $4C00,$3C35         ; msac d0,d3,acc1
            dc.w    $4E7A,$081C
            dc.w    $4E7A,$181D
            move.l  d0,(a1)+
            move.l  d1,(a1)+

            ; buf2[i] = BUTTERFLY_0(t_r, t_i, data[k+1], data[255-k])
            move.l  4(a0,d4.l),d0       ; data[k+1]
            neg.l   d4
            move.l  4(a4,d4.l),d1       ; data[255-k]
            dc.w    $4C00,$2024
            dc.w    $4C01,$3024
            dc.w    $4C01,$2035
            dc.w    $4C00,$3C35
            dc.w    $4E7A,$081C
            dc.w    $4E7A,$181D
            move.l  d0,(a5)+
            move.l  d1,(a5)+

            dbra.l  d5,.pre2_loop

            ; --- Stage 2: ifft64(buf1), ifft64(buf2) ---
            movea.l 60(sp),a0
            bsr.w   ac3_ifft64_int
            movea.l 64(sp),a0
            bsr.w   ac3_ifft64_int

            ; --- Stage 3: post-rotate + window/overlap (i = 0..31) ---
            ; Local frame for a_r, a_i, b_r, b_i, c_r, c_i, d_r, d_i (32 bytes)
            lea     -32(sp),sp
            ; Note: original params shifted by +32!
            ; data=80(sp), delay=84(sp), buf1=92(sp), buf2=96(sp)
            moveq   #0,d7               ; i = 0..31

.post2_loop:
            move.l  d7,d4
            lsl.l   #3,d4               ; i * 8 bytes

            movea.l 36(a6),a4           ; post2_q31
            move.l  0(a4,d4.l),d2       ; t_r = post2[i].real
            move.l  4(a4,d4.l),d3       ; t_i = post2[i].imag

            ; buf1[i] -> a_r, a_i
            movea.l 92(sp),a0
            move.l  0(a0,d4.l),d1       ; real
            move.l  4(a0,d4.l),d0       ; imag
            dc.w    $4C01,$2024         ; a_r
            dc.w    $4C00,$3024
            dc.w    $4C01,$3035         ; a_i
            dc.w    $4C00,$2C35
            dc.w    $4E7A,$581C         ; d5 = a_r
            move.l  d5,0(sp)
            dc.w    $4E7A,$581D         ; d5 = a_i
            move.l  d5,4(sp)

            ; buf1[63-i] -> b_r, b_i
            move.l  d4,d5
            neg.l   d5
            move.l  504(a0,d5.l),d1     ; real (63*8 = 504)
            move.l  508(a0,d5.l),d0     ; imag
            dc.w    $4C01,$3024         ; b_r
            dc.w    $4C00,$2024
            dc.w    $4C01,$2035         ; b_i
            dc.w    $4C00,$3C35
            dc.w    $4E7A,$581C         ; b_r
            move.l  d5,8(sp)
            dc.w    $4E7A,$581D         ; b_i
            move.l  d5,12(sp)

            ; buf2[i] -> c_r, c_i
            movea.l 96(sp),a0
            move.l  0(a0,d4.l),d1
            move.l  4(a0,d4.l),d0
            dc.w    $4C01,$2024         ; c_r
            dc.w    $4C00,$3024
            dc.w    $4C01,$3035         ; c_i
            dc.w    $4C00,$2C35
            dc.w    $4E7A,$581C         ; c_r
            move.l  d5,16(sp)
            dc.w    $4E7A,$581D         ; c_i
            move.l  d5,20(sp)

            ; buf2[63-i] -> d_r, d_i
            move.l  d4,d5
            neg.l   d5
            move.l  504(a0,d5.l),d1
            move.l  508(a0,d5.l),d0
            dc.w    $4C01,$3024         ; d_r
            dc.w    $4C00,$2024
            dc.w    $4C01,$2035         ; d_i
            dc.w    $4C00,$3C35
            dc.w    $4E7A,$581C         ; d_r
            move.l  d5,24(sp)
            dc.w    $4E7A,$581D         ; d_i
            move.l  d5,28(sp)

            ; Window + overlap-add
            movea.l 80(sp),a2           ; data
            movea.l 84(sp),a3           ; delay
            movea.l 8(a6),a5            ; window_q31

            ; --- Pair 0: idx = 2*i, ridx = 255-2*i, d=a_r, dl=delay[2*i], new_dl=c_i
            move.l  d4,d6               ; d6 = 8*i = (2*i)*4
            move.l  d6,d5
            neg.l   d5                  ; d5 = -8*i
            move.l  0(a5,d6.l),d2       ; w1 = window[2*i]
            move.l  1020(a5,d5.l),d3    ; w2 = window[255-2*i]
            move.l  0(a3,d6.l),d1       ; delay[2*i]
            move.l  20(sp),0(a3,d6.l)   ; delay[2*i] = c_i
            move.l  0(sp),d0            ; a_r
            dc.w    $4C01,$2024         ; maac d1,d2,acc0 (w1*delay)
            dc.w    $4C00,$3024         ; maac d0,d3,acc0 (+ w2*a_r) -> data[255-2*i]
            dc.w    $4C01,$3035         ; maac d1,d3,acc1 (w2*delay)
            dc.w    $4C00,$2C35         ; msac d0,d2,acc1 (- w1*a_r) -> data[2*i]
            dc.w    $4E7A,$081C
            move.l  d0,1020(a2,d5.l)    ; data[255-2*i]
            dc.w    $4E7A,$081D
            move.l  d0,0(a2,d6.l)       ; data[2*i]

            ; --- Pair 1: w1=window[128+2*i], w2=window[127-2*i], d=a_i, dl=delay[127-2*i], new_dl=c_r
            ; data[128+2*i] = w2*dl + w1*a_i
            ; data[127-2*i] = w1*dl - w2*a_i
            move.l  512(a5,d6.l),d2     ; w1 = window[128+2*i]
            move.l  508(a5,d5.l),d3     ; w2 = window[127-2*i]
            move.l  508(a3,d5.l),d1     ; delay[127-2*i]
            move.l  16(sp),508(a3,d5.l) ; delay[127-2*i] = c_r
            move.l  4(sp),d0            ; a_i
            dc.w    $4C01,$3024         ; w2*dl
            dc.w    $4C00,$2024         ; + w1*a_i -> data[128+2*i]
            dc.w    $4C01,$2035         ; w1*dl
            dc.w    $4C00,$3C35         ; - w2*a_i -> data[127-2*i]
            dc.w    $4E7A,$081C
            move.l  d0,512(a2,d6.l)     ; data[128+2*i]
            dc.w    $4E7A,$081D
            move.l  d0,508(a2,d5.l)     ; data[127-2*i]

            ; --- Pair 2: w1=window[2*i+1], w2=window[254-2*i], d=b_i, dl=delay[2*i+1], new_dl=d_r
            ; data[254-2*i] = w1*dl + w2*b_i
            ; data[2*i+1]   = w2*dl - w1*b_i
            move.l  4(a5,d6.l),d2       ; w1 = window[2*i+1]
            move.l  1016(a5,d5.l),d3    ; w2 = window[254-2*i]
            move.l  4(a3,d6.l),d1       ; delay[2*i+1]
            move.l  24(sp),4(a3,d6.l)   ; delay[2*i+1] = d_r
            move.l  12(sp),d0           ; b_i
            dc.w    $4C01,$2024         ; w1*dl
            dc.w    $4C00,$3024         ; + w2*b_i -> data[254-2*i]
            dc.w    $4C01,$3035         ; w2*dl
            dc.w    $4C00,$2C35         ; - w1*b_i -> data[2*i+1]
            dc.w    $4E7A,$081C
            move.l  d0,1016(a2,d5.l)    ; data[254-2*i]
            dc.w    $4E7A,$081D
            move.l  d0,4(a2,d6.l)       ; data[2*i+1]

            ; --- Pair 3: w1=window[129+2*i], w2=window[126-2*i], d=b_r, dl=delay[126-2*i], new_dl=d_i
            ; data[129+2*i] = w2*dl + w1*b_r
            ; data[126-2*i] = w1*dl - w2*b_r
            move.l  516(a5,d6.l),d2     ; w1 = window[129+2*i]
            move.l  504(a5,d5.l),d3     ; w2 = window[126-2*i]
            move.l  504(a3,d5.l),d1     ; delay[126-2*i]
            move.l  28(sp),504(a3,d5.l) ; delay[126-2*i] = d_i
            move.l  8(sp),d0            ; b_r
            dc.w    $4C01,$3024         ; w2*dl
            dc.w    $4C00,$2024         ; + w1*b_r -> data[129+2*i]
            dc.w    $4C01,$2035         ; w1*dl
            dc.w    $4C00,$3C35         ; - w2*b_r -> data[126-2*i]
            dc.w    $4E7A,$081C
            move.l  d0,516(a2,d6.l)     ; data[129+2*i]
            dc.w    $4E7A,$081D
            move.l  d0,504(a2,d5.l)     ; data[126-2*i]

            addq.l  #1,d7
            cmp.l   #32,d7
            blt.w   .post2_loop

            lea     32(sp),sp
            movem.l (sp)+,d2-d7/a2-a6
            rts

; ------------------------------------------------------------------
; Public: void ac3_imdct512_pre_nat_mac(const int32_t *data, int32_t *buf,
;                                       const int32_t *pre1_nat_q31);
; Natural order k = 0, 2, 4, ..., 254 (no fftorder table needed!)
; ------------------------------------------------------------------
_ac3_imdct512_pre_nat_mac:
            movem.l d2-d5/a2-a3,-(sp)
            ; 6 regs = 24B + 4B ret = 28(sp)
            movea.l 28(sp),a0           ; data (walks +8)
            movea.l 32(sp),a1           ; buf
            movea.l 36(sp),a2           ; pre1_nat_q31
            lea     1020(a0),a3         ; &data[255] (walks -8)
            moveq   #127,d5

            dc.w    $4E7A,$081C
            dc.w    $4E7A,$081D

.pn_loop:
            move.l  (a0),d0             ; data[2*n]
            addq.l  #8,a0
            move.l  (a3),d1             ; data[255 - 2*n]
            subq.l  #8,a3
            move.l  (a2)+,d2            ; t_r
            move.l  (a2)+,d3            ; t_i
            dc.w    $4C00,$2024
            dc.w    $4C01,$3024
            dc.w    $4C01,$2035
            dc.w    $4C00,$3C35
            dc.w    $4E7A,$081C
            dc.w    $4E7A,$181D
            move.l  d0,(a1)+
            move.l  d1,(a1)+
            dbra    d5,.pn_loop

            movem.l (sp)+,d2-d5/a2-a3
            rts

; ------------------------------------------------------------------
; Public: void ac3_imdct512_post_mac(const int32_t *buf, int32_t *data,
;                                    int32_t *delay, const int32_t *post1_q31,
;                                    const int32_t *window_q31);
; ------------------------------------------------------------------
_ac3_imdct512_post_mac:
            movem.l d2-d7/a2-a6,-(sp)
            ; 11 regs = 44B + 4B ret = 48(sp)
            movea.l 48(sp),a0           ; buf[0]
            lea     1016(a0),a1         ; &buf[127]
            movea.l 52(sp),a2           ; data
            movea.l 56(sp),a3           ; delay
            movea.l 60(sp),a4           ; post1_q31
            movea.l 64(sp),a5           ; window_q31
            lea     1024(a5),a6         ; &window_q31[256] (for pre-dec -(a6))
            moveq   #0,d7

            dc.w    $4E7A,$081C
            dc.w    $4E7A,$081D

.pm_loop:
            move.l  (a4)+,d2
            move.l  (a4)+,d3
            move.l  (a0)+,d1
            move.l  (a0)+,d0
            dc.w    $4C01,$2024
            dc.w    $4C00,$3024
            dc.w    $4C01,$3035
            dc.w    $4C00,$2C35
            dc.w    $4E7A,$481C
            dc.w    $4E7A,$581D

            move.l  (a1),d1
            move.l  4(a1),d0
            subq.l  #8,a1
            dc.w    $4C01,$3024
            dc.w    $4C00,$2024
            dc.w    $4C01,$2035
            dc.w    $4C00,$3C35
            dc.w    $4E7A,$681C
            move.l  d6,-(sp)
            dc.w    $4E7A,$681D

            move.l  (a5)+,d2
            move.l  -(a6),d3
            move.l  (a3),d1
            move.l  d5,(a3)+
            move.l  d4,d0
            dc.w    $4C01,$2024
            dc.w    $4C00,$3024
            dc.w    $4C01,$3035
            dc.w    $4C00,$2C35
            dc.w    $4E7A,$481C
            dc.w    $4E7A,$581D

            move.l  d5,0(a2,d7.l)
            move.l  d7,d0
            neg.l   d0
            move.l  d4,1020(a2,d0.l)

            move.l  (a5)+,d2
            move.l  -(a6),d3
            move.l  (a3),d1
            move.l  d6,(a3)+
            move.l  (sp)+,d0
            dc.w    $4C01,$3024
            dc.w    $4C00,$2024
            dc.w    $4C01,$2035
            dc.w    $4C00,$3C35
            dc.w    $4E7A,$481C
            dc.w    $4E7A,$581D

            move.l  d4,4(a2,d7.l)
            move.l  d7,d0
            neg.l   d0
            move.l  d5,1016(a2,d0.l)

            addq.l  #8,d7
            cmp.w   #512,d7
            blt.w   .pm_loop

            movem.l (sp)+,d2-d7/a2-a6
            rts
