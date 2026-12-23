; opus_pvq_asm.s
; Apollo 68080 Unified alg_unquant ASM (cwrsi + normalise_residual + exp_rotation + extract_collapse_mask)
; vasmm68k_mot -Fhunk -m68080 -opt-speed
; ABI: d0,d1,a0,a1 volatile; d2-d7,a2-a6 callee-saved

            section code,code

            xdef    _opus_alg_unquant_asm

; Internal: _celt_cos_pi_2 for d0.w -> returns d0.w (clobbers d0-d3)
; x2 = (x*x + 16384) >> 15
; 1 + min(32766, (32767 - x2) + P15(x2, -7651 + P15(x2, 8277 + P15(-626, x2))))
cos_pi2_sub:
            move.w  d0,d1
            muls.w  d1,d1               ; x * x
            add.l   #16384,d1
            add.l   d1,d1
            swap    d1                  ; d1.w = x2

            move.w  #-626,d0
            muls.w  d1,d0
            add.l   #16384,d0
            add.l   d0,d0
            swap    d0                  ; P15(-626, x2)
            ext.l   d0
            addi.l  #8277,d0
            muls.w  d1,d0
            add.l   #16384,d0
            add.l   d0,d0
            swap    d0                  ; P15(x2, ...)
            ext.l   d0
            addi.l  #-7651,d0
            muls.w  d1,d0
            add.l   #16384,d0
            add.l   d0,d0
            swap    d0
            ext.l   d0
            move.l  #32767,d2
            ext.l   d1
            sub.l   d1,d2               ; 32767 - x2
            add.l   d2,d0
            cmpi.l  #32766,d0
            ble.s   .cp2_ok
            move.l  #32766,d0
.cp2_ok:
            addq.l  #1,d0
            rts

; Internal: celt_cos_norm(d0.l) -> d0.w (clobbers d0-d3)
cos_norm_sub:
            andi.l  #$0001FFFF,d0
            cmpi.l  #65536,d0
            ble.s   .cn_le64k
            move.l  #131072,d1
            sub.l   d0,d1
            move.l  d1,d0
.cn_le64k:
            move.l  d0,d1
            andi.l  #$00007FFF,d1
            beq.s   .cn_exact
            cmpi.l  #32768,d0
            bge.s   .cn_ge32k
            bra.s   cos_pi2_sub
.cn_ge32k:
            move.l  #65536,d1
            sub.l   d0,d1
            move.l  d1,d0
            bsr.s   cos_pi2_sub
            neg.w   d0
            rts
.cn_exact:
            move.l  d0,d1
            andi.l  #$0000FFFF,d1
            beq.s   .cn_pi
            moveq   #0,d0
            rts
.cn_pi:
            andi.l  #$0001FFFF,d0
            beq.s   .cn_zero
            move.w  #-32767,d0
            rts
.cn_zero:
            move.w  #32767,d0
            rts

; Internal: exp_rotation1(a2=X, d0=len, d1=stride, d4.w=c, d5.w=s)
; Preserves d4-d7/a2-a6; clobbers d0-d3/a0-a1
exp_rot1_sub:
            movem.l d3/d6-d7/a3,-(sp)
            move.w  d5,d6
            neg.w   d6                  ; ms = -s
            movea.l #16384,a3

            move.l  d0,d7
            sub.l   d1,d7               ; len - stride
            subq.l  #1,d7
            blt.s   .er_bwd

            movea.l a2,a0               ; X
            move.l  d1,d2
            add.l   d2,d2               ; stride * 2
            lea     (a0,d2.l),a1        ; &X[stride]

            move.l  d0,-(sp)            ; save len
            move.l  d1,-(sp)            ; save stride
.er_fwd:
            move.w  (a0),d0             ; x1
            move.w  (a1),d1             ; x2
            move.w  d0,d2
            move.w  d1,d3
            muls.w  d4,d3               ; c * x2
            muls.w  d5,d2               ; s * x1
            add.l   d3,d2
            add.l   a3,d2
            add.l   d2,d2
            swap    d2
            muls.w  d4,d0               ; c * x1
            muls.w  d6,d1               ; ms * x2
            add.l   d1,d0
            add.l   a3,d0
            add.l   d0,d0
            swap    d0
            move.w  d2,(a1)+
            move.w  d0,(a0)+
            dbra.l  d7,.er_fwd
            move.l  (sp)+,d1            ; stride
            move.l  (sp)+,d0            ; len

.er_bwd:
            move.l  d1,d2
            add.l   d2,d2               ; 2 * stride
            move.l  d0,d7
            sub.l   d2,d7               ; len - 2*stride
            subq.l  #1,d7
            blt.s   .er_done

            move.l  d0,d3
            sub.l   d1,d3               ; len - stride
            add.l   d3,d3
            lea     (a2,d3.l),a1        ; &X[len - stride]
            movea.l a1,a0
            suba.l  d2,a0               ; &X[len - 2*stride]
.er_bwd_loop:
            move.w  -(a0),d0            ; x1
            move.w  -(a1),d1            ; x2
            move.w  d0,d2
            move.w  d1,d3
            muls.w  d4,d3
            muls.w  d5,d2
            add.l   d3,d2
            add.l   a3,d2
            add.l   d2,d2
            swap    d2
            muls.w  d4,d0
            muls.w  d6,d1
            add.l   d1,d0
            add.l   a3,d0
            add.l   d0,d0
            swap    d0
            move.w  d2,(a1)
            move.w  d0,(a0)
            dbra.l  d7,.er_bwd_loop
.er_done:
            movem.l (sp)+,d3/d6-d7/a3
            rts

; unsigned opus_alg_unquant_asm(int16_t *X, int N, int K, int spread, int B,
;                               uint32_t idx, int gain, const uint32_t *const *u_row);
_opus_alg_unquant_asm:
            movem.l d2-d7/a2-a6,-(sp)
            ; 11 regs = 44B + 4B ret = 48(sp)
            ; a6 = base sp:
            ; 48=X, 52=N, 56=K, 60=spread, 64=B, 68=idx, 72=gain, 76=u_row
            movea.l sp,a6

            move.l  52(a6),d0           ; N
            move.l  d0,d1
            add.l   d1,d1
            addq.l  #3,d1
            andi.l  #-4,d1
            suba.l  d1,sp               ; sp = int16_t iy[N]

            ; --- Stage 1: cwrsi(N, K, idx, iy, u_row) ---
            move.l  56(a6),d1           ; k
            move.l  68(a6),d2           ; i = idx
            movea.l sp,a0               ; iy (int16_t*)
            movea.l 76(a6),a1           ; u_row
            moveq   #0,d3               ; yy = 0
            move.l  d0,d6
            lsl.l   #2,d6               ; n * 4
            cmpi.l  #2,d0
            ble.w   .cw_n2

.cw_loop:
            cmp.l   d0,d1
            blt.s   .cw_lots_dims

            movea.l (a1,d6.l),a2        ; row = u_row[n]
            move.l  d1,d4
            lsl.l   #2,d4
            move.l  4(a2,d4.l),d5       ; p = row[k+1]
            moveq   #0,d7
            cmp.l   d5,d2
            bcs.s   .cw_lp_pos
            sub.l   d5,d2
            moveq   #-1,d7
.cw_lp_pos:
            movea.l d1,a3               ; k0 = k
            move.l  (a2,d6.l),d5        ; q = row[n]
            cmp.l   d2,d5
            bls.s   .cw_lp_else
            move.l  d0,d1               ; k = n
            lea     (a1,d6.l),a4
.cw_lp_dn:
            subq.l  #1,d1
            movea.l -(a4),a5
            move.l  (a5,d6.l),d5
            cmp.l   d2,d5
            bhi.s   .cw_lp_dn
            bra.s   .cw_got_p
.cw_lp_else:
            lea     (a2,d4.l),a4
            move.l  (a4),d5
            cmp.l   d2,d5
            bls.s   .cw_got_p
.cw_lp_row:
            subq.l  #1,d1
            move.l  -(a4),d5
            cmp.l   d2,d5
            bhi.s   .cw_lp_row
.cw_got_p:
            sub.l   d5,d2
            move.l  a3,d4
            sub.l   d1,d4
            add.l   d7,d4
            eor.l   d7,d4
            move.w  d4,(a0)+            ; *iy++ = (int16_t)val
            muls.w  d4,d4
            add.l   d4,d3
            bra.s   .cw_next

.cw_lots_dims:
            move.l  d1,d4
            lsl.l   #2,d4
            lea     (a1,d4.l),a4
            movea.l (a4),a5
            move.l  (a5,d6.l),d5        ; p
            movea.l 4(a4),a5
            move.l  (a5,d6.l),d4        ; q
            cmp.l   d5,d2
            bcs.s   .cw_ld_nz
            cmp.l   d4,d2
            bcc.s   .cw_ld_nz
            sub.l   d5,d2
            clr.w   (a0)+
            bra.s   .cw_next
.cw_ld_nz:
            moveq   #0,d7
            cmp.l   d4,d2
            bcs.s   .cw_ld_pos
            sub.l   d4,d2
            moveq   #-1,d7
.cw_ld_pos:
            movea.l d1,a3               ; k0 = k
.cw_ld_dn:
            subq.l  #1,d1
            movea.l -(a4),a5
            move.l  (a5,d6.l),d5
            cmp.l   d2,d5
            bhi.s   .cw_ld_dn
            sub.l   d5,d2
            move.l  a3,d4
            sub.l   d1,d4
            add.l   d7,d4
            eor.l   d7,d4
            move.w  d4,(a0)+
            muls.w  d4,d4
            add.l   d4,d3

.cw_next:
            subq.l  #1,d0
            subq.l  #4,d6
            cmpi.l  #2,d0
            bgt.w   .cw_loop

.cw_n2:
            move.l  d1,d5
            add.l   d5,d5
            addq.l  #1,d5
            moveq   #0,d7
            cmp.l   d5,d2
            bcs.s   .cw_n2_pos
            sub.l   d5,d2
            moveq   #-1,d7
.cw_n2_pos:
            movea.l d1,a3
            move.l  d2,d1
            addq.l  #1,d1
            lsr.l   #1,d1
            beq.s   .cw_n2_zk
            move.l  d1,d4
            add.l   d4,d4
            subq.l  #1,d4
            sub.l   d4,d2
.cw_n2_zk:
            move.l  a3,d4
            sub.l   d1,d4
            add.l   d7,d4
            eor.l   d7,d4
            move.w  d4,(a0)+
            muls.w  d4,d4
            add.l   d4,d3

            move.l  d2,d7
            neg.l   d7
            move.l  d1,d4
            add.l   d7,d4
            eor.l   d7,d4
            move.w  d4,(a0)
            muls.w  d4,d4
            add.l   d4,d3               ; d3 = Ryy

            ; --- Stage 2: normalise_residual ---
            bfffo   d3{#0:#32},d0
            moveq   #31,d1
            sub.l   d0,d1               ; celt_ilog2(Ryy)
            asr.l   #1,d1               ; k = celt_ilog2(Ryy) >> 1
            move.l  d1,d2
            subq.l  #7,d2
            add.l   d2,d2               ; 2*(k-7)
            blt.s   .nr_shl
            asr.l   d2,d3               ; t = Ryy >> 2*(k-7)
            bra.s   .nr_rsqrt
.nr_shl:
            neg.l   d2
            lsl.l   d2,d3               ; t = Ryy << -2*(k-7)
.nr_rsqrt:
            ; celt_rsqrt_norm(t in d3): n = t - 32768
            subi.l  #32768,d3           ; d3.w = n
            move.w  d3,d0
            muls.w  #6713,d0
            add.l   d0,d0
            swap    d0
            addi.w  #-13490,d0
            muls.w  d3,d0
            add.l   d0,d0
            swap    d0
            addi.w  #23557,d0           ; d0.w = r
            move.w  d0,d2               ; save r in d2.w
            muls.w  d0,d0
            add.l   d0,d0
            swap    d0                  ; d0.w = r2
            move.w  d0,d4               ; save r2
            muls.w  d3,d0
            add.l   d0,d0
            swap    d0                  ; Q15(r2, n)
            add.w   d4,d0
            subi.w  #16384,d0
            add.w   d0,d0               ; d0.w = y
            move.w  d0,d4               ; save y
            muls.w  #12288,d0
            add.l   d0,d0
            swap    d0
            subi.w  #16384,d0
            muls.w  d4,d0
            add.l   d0,d0
            swap    d0
            muls.w  d2,d0
            add.l   d0,d0
            swap    d0
            add.w   d2,d0               ; d0.w = rsqrt

            move.l  72(a6),d4           ; gain
            muls.w  d4,d0
            add.l   #16384,d0
            add.l   d0,d0
            swap    d0                  ; d0.w = g = P15(rsqrt, gain)

            movea.l sp,a0               ; iy
            movea.l 48(a6),a1           ; X
            move.l  52(a6),d7           ; N
            move.l  d1,d3
            addq.l  #1,d3               ; k + 1
            moveq   #1,d4
            lsl.l   d1,d4               ; 1 << k
            subq.l  #1,d7
.nr_loop:
            move.w  (a0)+,d2
            muls.w  d0,d2
            add.l   d4,d2
            asr.l   d3,d2
            move.w  d2,(a1)+
            dbra.l  d7,.nr_loop

            ; --- Stage 3: exp_rotation(X, N, -1, B, K, spread) ---
            move.l  52(a6),d0           ; N
            move.l  56(a6),d1           ; K
            move.l  60(a6),d2           ; spread
            beq.s   .stage4             ; spread == SPREAD_NONE (0)
            add.l   d1,d1               ; 2*K
            cmp.l   d0,d1
            bge.s   .stage4             ; 2*K >= N

            ; factor = 20 - 5*spread (1->15, 2->10, 3->5)
            moveq   #20,d3
            move.l  d2,d4
            lsl.l   #2,d4
            add.l   d2,d4               ; 5*spread
            sub.l   d4,d3               ; factor
            mulu.l  56(a6),d3           ; factor * K
            add.l   d0,d3               ; N + factor*K
            move.l  d0,d2
            mulu.l  #32767,d2           ; 32767 * N
            divs.l  d3,d2               ; gain
            muls.w  d2,d2
            swap    d2
            ext.l   d2                  ; theta = (gain*gain) >> 16

            move.l  d2,d0
            move.l  d2,-(sp)
            bsr.w   cos_norm_sub
            move.w  d0,d4               ; d4.w = c
            move.l  (sp)+,d2
            move.l  #32767,d0
            sub.l   d2,d0
            bsr.w   cos_norm_sub
            move.w  d0,d5               ; d5.w = s

            move.l  64(a6),d6           ; stride = B
            move.l  52(a6),d0           ; len = N
            moveq   #0,d7               ; stride2 = 0
            move.l  d6,d1
            lsl.l   #3,d1               ; 8 * stride
            cmp.l   d1,d0
            blt.s   .er_no_s2
            moveq   #1,d7               ; stride2 = 1
            move.l  d6,d2
            lsr.l   #2,d2               ; stride >> 2
.er_s2_loop:
            move.l  d7,d1
            muls.w  d7,d1
            add.l   d7,d1               ; s2*s2 + s2
            mulu.l  d6,d1
            add.l   d2,d1
            cmp.l   d0,d1
            bge.s   .er_no_s2
            addq.l  #1,d7
            bra.s   .er_s2_loop
.er_no_s2:
            cmpi.l  #1,d6
            ble.s   .er_s1
            divu.l  d6,d0               ; len = N / B
.er_s1:
            move.l  d0,d3               ; len per block
            movea.l 48(a6),a2           ; X
            subq.l  #1,d6               ; B - 1
.er_blk_loop:
            tst.l   d7
            beq.s   .er_skip_s2
            exg     d4,d5               ; pass (s, c) for stride2
            move.l  d3,d0
            move.l  d7,d1
            bsr.w   exp_rot1_sub
            exg     d4,d5               ; restore (c, s)
.er_skip_s2:
            move.l  d3,d0
            moveq   #1,d1
            bsr.w   exp_rot1_sub
            adda.l  d3,a2
            adda.l  d3,a2               ; X += len (2 bytes per int16_t)
            dbra.l  d6,.er_blk_loop

.stage4:
            ; --- Stage 4: extract_collapse_mask(iy, N, B) ---
            move.l  64(a6),d2           ; B
            cmpi.l  #1,d2
            bgt.s   .cm_gt1
            moveq   #1,d0
            bra.s   .au_done
.cm_gt1:
            move.l  52(a6),d3           ; N
            divu.l  d2,d3               ; N0 = N / B
            movea.l sp,a0               ; iy
            moveq   #0,d0               ; collapse_mask = 0
            moveq   #0,d4               ; bit index i = 0
            subq.l  #1,d2               ; B - 1
.cm_outer:
            moveq   #0,d5               ; tmp = 0
            move.l  d3,d6
            subq.l  #1,d6               ; N0 - 1
.cm_inner:
            or.w    (a0)+,d5
            dbra.l  d6,.cm_inner
            tst.w   d5
            beq.s   .cm_zero
            bset    d4,d0
.cm_zero:
            addq.l  #1,d4
            dbra.l  d2,.cm_outer

.au_done:
            movea.l a6,sp
            movem.l (sp)+,d2-d7/a2-a6
            rts
            end
