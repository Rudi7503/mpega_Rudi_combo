; aac_imdct_mac.s
; Apollo 68080 EMAC-Routinen fuer FAAD2 IMDCT & Filterbank Window/Overlap
; vasmm68k_mot -Fhunk -m68080 -opt-speed

            section code,code

            xdef    _aac_imdct_pre_mac
            xdef    _aac_imdct_post_mac
            xdef    _aac_win_ov_long_mac
            xdef    _aac_imdct_reorder_asm
            xdef    _aac_win_ov_start_mac
            xdef    _aac_win_ov_stop_mac
            xdef    _aac_win_ov_short_mac

; void aac_imdct_pre_mac(const int32_t *X_in, int32_t *Z1, const int32_t *sincos,
;                        uint32_t N2, uint32_t N4);
_aac_imdct_pre_mac:
            movem.l d2-d4/a2-a3,-(sp)
            ; 5 regs = 20B + 4B ret = 24(sp)
            movea.l 24(sp),a0           ; X_in
            move.l  36(sp),d0           ; N2
            lsl.l   #2,d0
            lea     (a0,d0.l),a2        ; &X_in[N2]
            movea.l 28(sp),a1           ; Z1
            movea.l 32(sp),a3           ; sincos
            move.l  40(sp),d4           ; N4
            subq.l  #1,d4
            blt.s   .pre_done

            dc.w    $4E7A,$081C         ; clear ACC0
            dc.w    $4E7A,$081D         ; clear ACC1

.pre_loop:
            move.l  (a0),d0             ; x1 = X_in[2*k]
            addq.l  #8,a0
            subq.l  #8,a2
            move.l  4(a2),d1            ; x2 = X_in[N2 - 1 - 2*k]
            move.l  (a3)+,d2            ; c1 = RE(sincos[k])
            move.l  (a3)+,d3            ; c2 = IM(sincos[k])

            ; ACC0 = x1*c1 + x2*c2 -> IM(Z1[k])
            ; ACC1 = x2*c1 - x1*c2 -> RE(Z1[k])
            dc.w    $4C00,$2024         ; maac d0,d2,acc0
            dc.w    $4C01,$3024         ; maac d1,d3,acc0
            dc.w    $4C01,$2035         ; maac d1,d2,acc1
            dc.w    $4C00,$3C35         ; msac d0,d3,acc1
            dc.w    $4E7A,$081C         ; d0 = ACC0 (IM)
            dc.w    $4E7A,$181D         ; d1 = ACC1 (RE)
            move.l  d1,(a1)+            ; RE(Z1[k])
            move.l  d0,(a1)+            ; IM(Z1[k])
            dbra.l  d4,.pre_loop
.pre_done:
            movem.l (sp)+,d2-d4/a2-a3
            rts

; void aac_imdct_post_mac(int32_t *Z1, const int32_t *sincos, uint32_t N4);
_aac_imdct_post_mac:
            movem.l d2-d4,-(sp)
            ; 3 regs = 12B + 4B ret = 16(sp)
            movea.l 16(sp),a0           ; Z1
            movea.l 20(sp),a1           ; sincos
            move.l  24(sp),d4           ; N4
            subq.l  #1,d4
            blt.s   .post_done

            dc.w    $4E7A,$081C         ; clear ACC0
            dc.w    $4E7A,$081D         ; clear ACC1

.post_loop:
            move.l  (a0),d1             ; x2 = RE(Z1[k])
            move.l  4(a0),d0            ; x1 = IM(Z1[k])
            move.l  (a1)+,d2            ; c1 = RE(sincos[k])
            move.l  (a1)+,d3            ; c2 = IM(sincos[k])

            ; ComplexMult(&IM(Z1[k]), &RE(Z1[k]), IM(x), RE(x), c1, c2)
            ; ACC0 = x1*c1 + x2*c2 -> IM(Z1[k])
            ; ACC1 = x2*c1 - x1*c2 -> RE(Z1[k])
            dc.w    $4C00,$2024         ; maac d0,d2,acc0
            dc.w    $4C01,$3024         ; maac d1,d3,acc0
            dc.w    $4C01,$2035         ; maac d1,d2,acc1
            dc.w    $4C00,$3C35         ; msac d0,d3,acc1
            dc.w    $4E7A,$081C         ; d0 = ACC0 (IM)
            dc.w    $4E7A,$181D         ; d1 = ACC1 (RE)
            move.l  d1,(a0)+            ; RE(Z1[k])
            move.l  d0,(a0)+            ; IM(Z1[k])
            dbra.l  d4,.post_loop
.post_done:
            movem.l (sp)+,d2-d4
            rts

; void aac_win_ov_long_mac(const int32_t *transf_buf, int32_t *overlap,
;                          int32_t *time_out, const int32_t *win_prev,
;                          const int32_t *win_cur, uint32_t nlong);
_aac_win_ov_long_mac:
            movem.l d2-d3/a2-a4,-(sp)
            ; 5 regs = 20B + 4B ret = 24(sp)
            movea.l 24(sp),a0           ; transf_buf
            movea.l 28(sp),a1           ; overlap
            movea.l 32(sp),a2           ; time_out
            movea.l 36(sp),a3           ; win_prev
            move.l  44(sp),d3           ; nlong
            lsr.l   #1,d3               ; nlong / 2 pairs
            subq.l  #1,d3
            blt.s   .wo_done

            dc.w    $4E7A,$081C         ; clear ACC0
            dc.w    $4E7A,$081D         ; clear ACC1
            move.l  d3,d1
.wo_l1:
            move.l  (a0)+,d0
            dc.w    $4C1B,$0024         ; macl (a3)+,d0,acc0
            move.l  (a0)+,d2
            dc.w    $4C1B,$2035         ; macl (a3)+,d2,acc1
            dc.w    $4E7A,$081C         ; movec ACC0,d0
            add.l   (a1)+,d0
            move.l  d0,(a2)+
            dc.w    $4E7A,$281D         ; movec ACC1,d2
            add.l   (a1)+,d2
            move.l  d2,(a2)+
            dbra.l  d1,.wo_l1

            ; Loop 2: overlap[i] = MUL_F(transf_buf[nlong+i], win_cur[nlong-1-i])
            movea.l 28(sp),a1           ; overlap
            movea.l 40(sp),a4           ; win_cur
            move.l  44(sp),d0
            lsl.l   #2,d0
            adda.l  d0,a4               ; &win_cur[nlong]
            move.l  d3,d1
.wo_l2:
            move.l  (a0)+,d0
            dc.w    $4C24,$0024         ; macl -(a4),d0,acc0
            move.l  (a0)+,d2
            dc.w    $4C24,$2035         ; macl -(a4),d2,acc1
            dc.w    $4E7A,$081C         ; movec ACC0,d0
            move.l  d0,(a1)+
            dc.w    $4E7A,$281D         ; movec ACC1,d2
            move.l  d2,(a1)+
            dbra.l  d1,.wo_l2
.wo_done:
            movem.l (sp)+,d2-d3/a2-a4
            rts

; void aac_imdct_reorder_asm(const int32_t *Z1, int32_t *X_out, uint32_t N8);
_aac_imdct_reorder_asm:
            movem.l d2-d7/a2-a6,-(sp)
            ; 11 regs = 44B + 4B ret = 48(sp)
            movea.l 48(sp),a0           ; Z1
            movea.l 52(sp),a4           ; X_out
            move.l  56(sp),d7           ; N8
            move.l  d7,d5
            lsl.l   #3,d5               ; d5 = N8 * 8 = N4 * 4 bytes

            lea     (a0,d5.l),a1        ; Z1 + N8 (backward)
            movea.l a1,a2               ; Z1 + N8 (forward)
            lea     (a1,d5.l),a3        ; Z1 + N4 (backward)
            lea     (a4,d5.l),a5        ; X_out + N4
            lea     (a5,d5.l),a6        ; X_out + N2

            subq.l  #1,d7
            blt.s   .reord_done
.reord_loop:
            move.l  (a2)+,d0            ; RE(Z1[N8 + m])
            move.l  (a2)+,d1            ; IM(Z1[N8 + m])
            subq.l  #8,a1
            move.l  (a1),d2             ; RE(Z1[N8 - 1 - m])
            neg.l   d2
            move.l  4(a1),d3            ; IM(Z1[N8 - 1 - m])
            neg.l   d3
            move.l  d1,(a4)+            ; X_out[2*m]
            move.l  d2,(a4)+            ; X_out[2*m + 1]
            move.l  d0,d4               ; save RE(Z1[N8 + m])

            move.l  (a0)+,d0            ; RE(Z1[m])
            move.l  (a0)+,d1            ; IM(Z1[m])
            neg.l   d1                  ; -IM(Z1[m])
            subq.l  #8,a3
            move.l  (a3),d2             ; RE(Z1[N4 - 1 - m])
            move.l  4(a3),d6            ; IM(Z1[N4 - 1 - m])
            neg.l   d6
            move.l  d0,(a5)+            ; X_out[N4 + 2*m]
            move.l  d6,(a5)+            ; X_out[N4 + 2*m + 1]

            move.l  d1,0(a6,d5.l)       ; X_out[N2 + N4 + 2*m]
            move.l  d2,4(a6,d5.l)       ; X_out[N2 + N4 + 2*m + 1]
            move.l  d4,(a6)+            ; X_out[N2 + 2*m]
            move.l  d3,(a6)+            ; X_out[N2 + 2*m + 1]

            dbra.l  d7,.reord_loop
.reord_done:
            movem.l (sp)+,d2-d7/a2-a6
            rts

; void aac_win_ov_start_mac(const int32_t *transf_buf, int32_t *overlap,
;                           int32_t *time_out, const int32_t *win_prev,
;                           const int32_t *win_short, uint32_t nlong,
;                           uint32_t nflat_ls, uint32_t nshort);
_aac_win_ov_start_mac:
            movem.l d2-d4/a2-a4,-(sp)
            ; 6 regs = 24B + 4B ret = 28(sp)
            ; 28=tb, 32=ov, 36=out, 40=win_prev, 44=win_short, 48=nlong, 52=nflat_ls, 56=nshort
            movea.l 28(sp),a0           ; transf_buf
            movea.l 32(sp),a1           ; overlap
            movea.l 36(sp),a2           ; time_out
            movea.l 40(sp),a3           ; win_prev
            move.l  48(sp),d2           ; nlong
            subq.l  #1,d2
            blt.s   .ws_done

            dc.w    $4E7A,$081C         ; clear ACC0
            move.l  d2,d1
.ws_l1:
            move.l  (a0)+,d0
            dc.w    $4C1B,$0024         ; macl (a3)+,d0,acc0
            dc.w    $4E7A,$081C         ; movec ACC0,d0
            add.l   (a1)+,d0
            move.l  d0,(a2)+
            dbra.l  d1,.ws_l1

            ; Loop 2a: overlap[0..nflat_ls-1] = transf_buf[nlong..]
            movea.l 32(sp),a1           ; overlap
            move.l  52(sp),d1           ; nflat_ls
            subq.l  #1,d1
            blt.s   .ws_2b
.ws_2a:
            move.l  (a0)+,(a1)+
            dbra.l  d1,.ws_2a

.ws_2b:
            ; Loop 2b: overlap[nflat_ls..] = MUL_F(tb[..], win_short[nshort-1-i])
            movea.l 44(sp),a4           ; win_short
            move.l  56(sp),d1           ; nshort
            move.l  d1,d0
            lsl.l   #2,d0
            adda.l  d0,a4               ; &win_short[nshort]
            subq.l  #1,d1
            blt.s   .ws_2c
.ws_2b_loop:
            move.l  (a0)+,d0
            dc.w    $4C24,$0024         ; macl -(a4),d0,acc0
            dc.w    $4E7A,$081C         ; movec ACC0,d0
            move.l  d0,(a1)+
            dbra.l  d1,.ws_2b_loop

.ws_2c:
            move.l  52(sp),d1           ; nflat_ls
            subq.l  #1,d1
            blt.s   .ws_done
.ws_2c_loop:
            clr.l   (a1)+
            dbra.l  d1,.ws_2c_loop
.ws_done:
            movem.l (sp)+,d2-d4/a2-a4
            rts

; void aac_win_ov_stop_mac(const int32_t *transf_buf, int32_t *overlap,
;                          int32_t *time_out, const int32_t *win_short_prev,
;                          const int32_t *win_long, uint32_t nlong,
;                          uint32_t nflat_ls, uint32_t nshort);
_aac_win_ov_stop_mac:
            movem.l d2-d4/a2-a4,-(sp)
            ; 28=tb, 32=ov, 36=out, 40=win_short_prev, 44=win_long, 48=nlong, 52=nflat_ls, 56=nshort
            movea.l 28(sp),a0           ; transf_buf
            movea.l 32(sp),a1           ; overlap
            movea.l 36(sp),a2           ; time_out
            dc.w    $4E7A,$081C         ; clear ACC0

            ; Loop 1a: time_out[0..nflat_ls-1] = overlap[0..nflat_ls-1]
            move.l  52(sp),d1           ; nflat_ls
            move.l  d1,d2
            lsl.l   #2,d2
            adda.l  d2,a0               ; &transf_buf[nflat_ls]
            subq.l  #1,d1
            blt.s   .wp_1b
.wp_1a:
            move.l  (a1)+,(a2)+
            dbra.l  d1,.wp_1a

.wp_1b:
            ; Loop 1b: nshort samples with win_short_prev
            movea.l 40(sp),a3           ; win_short_prev
            move.l  56(sp),d1           ; nshort
            subq.l  #1,d1
            blt.s   .wp_1c
.wp_1b_loop:
            move.l  (a0)+,d0
            dc.w    $4C1B,$0024         ; macl (a3)+,d0,acc0
            dc.w    $4E7A,$081C         ; movec ACC0,d0
            add.l   (a1)+,d0
            move.l  d0,(a2)+
            dbra.l  d1,.wp_1b_loop

.wp_1c:
            ; Loop 1c: nflat_ls samples: overlap + transf_buf
            move.l  52(sp),d1
            subq.l  #1,d1
            blt.s   .wp_2
.wp_1c_loop:
            move.l  (a0)+,d0
            add.l   (a1)+,d0
            move.l  d0,(a2)+
            dbra.l  d1,.wp_1c_loop

.wp_2:
            ; Loop 2: overlap[0..nlong-1] = MUL_F(tb[nlong+i], win_long[nlong-1-i])
            movea.l 32(sp),a1           ; overlap
            movea.l 44(sp),a4           ; win_long
            move.l  48(sp),d1           ; nlong
            move.l  d1,d0
            lsl.l   #2,d0
            adda.l  d0,a4               ; &win_long[nlong]
            subq.l  #1,d1
            blt.s   .wp_done
.wp_2_loop:
            move.l  (a0)+,d0
            dc.w    $4C24,$0024         ; macl -(a4),d0,acc0
            dc.w    $4E7A,$081C         ; movec ACC0,d0
            move.l  d0,(a1)+
            dbra.l  d1,.wp_2_loop
.wp_done:
            movem.l (sp)+,d2-d4/a2-a4
            rts

; void aac_win_ov_short_mac(const int32_t *transf_buf, int32_t *overlap,
;                           int32_t *time_out, const int32_t *win_short_prev,
;                           const int32_t *win_short, uint32_t nlong,
;                           uint32_t nflat_ls, uint32_t nshort, uint32_t trans);
_aac_win_ov_short_mac:
            movem.l d2-d7/a2-a6,-(sp)
            ; 11 regs = 44B + 4B ret = 48(sp)
            ; 48=tb, 52=ov, 56=out, 60=wsp, 64=ws, 68=nlong, 72=nflat_ls, 76=nshort, 80=trans
            movea.l 48(sp),a0           ; transf_buf
            movea.l 52(sp),a1           ; overlap
            movea.l 56(sp),a2           ; time_out
            dc.w    $4E7A,$081C         ; clear ACC0

            ; 1) time_out[0..nflat_ls-1] = overlap[0..nflat_ls-1]
            move.l  72(sp),d1           ; nflat_ls
            subq.l  #1,d1
            blt.s   .wsh_b0
.wsh_flat:
            move.l  (a1)+,(a2)+
            dbra.l  d1,.wsh_flat

.wsh_b0:
            ; 2) b=0: time_out[nflat_ls + i] = overlap[nflat_ls + i] + MUL_F(tb[i], wsp[i])
            movea.l 60(sp),a3           ; wsp
            move.l  76(sp),d5           ; nshort
            move.l  d5,d6
            lsl.l   #2,d6               ; nshort_bytes
            move.l  d5,d1
            subq.l  #1,d1
.wsh_b0_l:
            move.l  (a0)+,d0
            dc.w    $4C1B,$0024         ; macl (a3)+,d0,acc0
            dc.w    $4E7A,$081C         ; movec ACC0,d0
            add.l   (a1)+,d0
            move.l  d0,(a2)+
            dbra.l  d1,.wsh_b0_l

            ; 3) b=1,2,3: a0=&tb[nshort], a1=&ov[nflat_ls+nshort], a2=&out[nflat_ls+nshort]
            movea.l 64(sp),a4           ; ws
            lea     (a4,d6.l),a5        ; &ws[nshort]
            moveq   #2,d4               ; 3 blocks
.wsh_b13:
            movea.l 64(sp),a4           ; ws[0]
            lea     (a4,d6.l),a5        ; ws[nshort]
            lea     (a0,d6.l),a6        ; tb_next = &tb[2*b*nshort]
            move.l  d5,d1
            subq.l  #1,d1
.wsh_b13_l:
            move.l  (a0)+,d0
            dc.w    $4C25,$0024         ; macl -(a5),d0,acc0
            dc.w    $4E7A,$081C         ; movec ACC0,d0
            move.l  d0,d2
            move.l  (a6)+,d0
            dc.w    $4C1C,$0024         ; macl (a4)+,d0,acc0
            dc.w    $4E7A,$081C         ; movec ACC0,d0
            add.l   d2,d0
            add.l   (a1)+,d0
            move.l  d0,(a2)+
            dbra.l  d1,.wsh_b13_l
            movea.l a6,a0               ; advance tb past both halves
            dbra    d4,.wsh_b13

            ; 4) b=4: first `trans` samples -> time_out; remaining (nshort - trans) -> overlap[0..]
            movea.l 64(sp),a4           ; ws[0]
            lea     (a4,d6.l),a5        ; ws[nshort]
            lea     (a0,d6.l),a6
            move.l  80(sp),d4           ; trans
            move.l  d4,d1
            subq.l  #1,d1
            blt.s   .wsh_b4_ov
.wsh_b4_out:
            move.l  (a0)+,d0
            dc.w    $4C25,$0024
            dc.w    $4E7A,$081C
            move.l  d0,d2
            move.l  (a6)+,d0
            dc.w    $4C1C,$0024
            dc.w    $4E7A,$081C
            add.l   d2,d0
            add.l   (a1)+,d0
            move.l  d0,(a2)+
            dbra.l  d1,.wsh_b4_out

.wsh_b4_ov:
            movea.l 52(sp),a1           ; overlap[0]
            move.l  d5,d1
            sub.l   d4,d1               ; nshort - trans
            subq.l  #1,d1
            blt.s   .wsh_b57
.wsh_b4_ov_l:
            move.l  (a0)+,d0
            dc.w    $4C25,$0024
            dc.w    $4E7A,$081C
            move.l  d0,d2
            move.l  (a6)+,d0
            dc.w    $4C1C,$0024
            dc.w    $4E7A,$081C
            add.l   d2,d0
            move.l  d0,(a1)+
            dbra.l  d1,.wsh_b4_ov_l

.wsh_b57:
            movea.l a6,a0
            ; 5) b=5,6,7 -> overlap
            moveq   #2,d4
.wsh_b57_outer:
            movea.l 64(sp),a4
            lea     (a4,d6.l),a5
            lea     (a0,d6.l),a6
            move.l  d5,d1
            subq.l  #1,d1
.wsh_b57_l:
            move.l  (a0)+,d0
            dc.w    $4C25,$0024
            dc.w    $4E7A,$081C
            move.l  d0,d2
            move.l  (a6)+,d0
            dc.w    $4C1C,$0024
            dc.w    $4E7A,$081C
            add.l   d2,d0
            move.l  d0,(a1)+
            dbra.l  d1,.wsh_b57_l
            movea.l a6,a0
            dbra    d4,.wsh_b57_outer

            ; 6) Last half-block (tb[15*nshort]) * ws[nshort-1-i] -> overlap
            movea.l 64(sp),a5
            adda.l  d6,a5               ; &ws[nshort]
            move.l  d5,d1
            subq.l  #1,d1
.wsh_last:
            move.l  (a0)+,d0
            dc.w    $4C25,$0024
            dc.w    $4E7A,$081C
            move.l  d0,(a1)+
            dbra.l  d1,.wsh_last

            ; 7) Clear remaining nflat_ls samples of overlap
            move.l  72(sp),d1
            subq.l  #1,d1
            blt.s   .wsh_done
.wsh_clr:
            clr.l   (a1)+
            dbra.l  d1,.wsh_clr
.wsh_done:
            movem.l (sp)+,d2-d7/a2-a6
            rts
            end
