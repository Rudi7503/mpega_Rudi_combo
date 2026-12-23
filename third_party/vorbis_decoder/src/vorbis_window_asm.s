; vorbis_window_asm.s - Fast 68080 Ogg Vorbis overlap-window apply
; Matches Tremor _vorbis_apply_window() bit-exactly (MULT31 = (muls.l hi)<<1).
;
; void vorbis_apply_window_asm(ogg_int32_t *d, const ogg_int32_t *lw,
;                              const ogg_int32_t *rw, long n,
;                              long ln, long rn);
;   4(sp)  = d
;   8(sp)  = lw (left window pointer)
;   12(sp) = rw (right window pointer)
;   16(sp) = n
;   20(sp) = ln
;   24(sp) = rn

        XDEF    _vorbis_apply_window_asm

        section .text,code

_vorbis_apply_window_asm:
        movem.l d2-d5/a2-a3,-(sp)
        ; stack shifted by 24 bytes
        movea.l 28(sp),a0       ; d
        movea.l 32(sp),a1       ; lw
        movea.l 36(sp),a2       ; rw
        move.l  40(sp),d0       ; n
        move.l  44(sp),d1       ; ln
        move.l  48(sp),d2       ; rn

        ; leftbegin = (n >> 2) - (ln >> 2)
        move.l  d0,d3
        lsr.l   #2,d3           ; n/4
        move.l  d1,d4
        lsr.l   #2,d4           ; ln/4
        move.l  d3,d5
        sub.l   d4,d5           ; leftbegin

        ; 1. Zero [0, leftbegin)
        moveq   #0,d4
        tst.l   d5
        ble.s   .left_win
        subq.l  #1,d5
.zero_left:
        move.l  d4,(a0)+
        dbf     d5,.zero_left

.left_win:
        ; 2. Left window: ln/2 samples, d[i] = MULT31(d[i], lw[p++])
        lsr.l   #1,d1           ; ln/2
        tst.l   d1
        ble.s   .right_setup
        subq.l  #1,d1
.left_loop:
        move.l  (a0),d4
        muls.l  (a1)+,d5:d4
        add.l   d5,d5
        move.l  d5,(a0)+
        dbf     d1,.left_loop

.right_setup:
        ; rightbegin = (n >> 1) + (n >> 2) - (rn >> 2)
        move.l  d0,d4
        lsr.l   #1,d4           ; n/2
        add.l   d3,d4           ; 3*n/4
        move.l  d2,d5
        lsr.l   #2,d5           ; rn/4
        sub.l   d5,d4           ; rightbegin
        movea.l 28(sp),a0
        lsl.l   #2,d4
        adda.l  d4,a0           ; a0 = &d[rightbegin]

        ; a3 = &rw[rn/2] (walk backwards with -(a3))
        lsr.l   #1,d2           ; rn/2
        move.l  d2,d3
        lsl.l   #2,d3
        lea     0(a2,d3.l),a3

        ; 3. Right window: rn/2 samples, d[i] = MULT31(d[i], rw[--p])
        move.l  d2,d1
        tst.l   d1
        ble.s   .zero_right_setup
        subq.l  #1,d1
.right_loop:
        move.l  (a0),d4
        muls.l  -(a3),d5:d4
        add.l   d5,d5
        move.l  d5,(a0)+
        dbf     d1,.right_loop

.zero_right_setup:
        ; rightend = rightbegin + rn/2  (in bytes: a0 - d)
        movea.l 28(sp),a1
        move.l  d0,d3
        lsl.l   #2,d3
        adda.l  d3,a1           ; end = &d[n]
        move.l  a1,d1
        sub.l   a0,d1
        lsr.l   #2,d1
        moveq   #0,d4
        tst.l   d1
        ble.s   .done
        subq.l  #1,d1
.zero_right:
        move.l  d4,(a0)+
        dbf     d1,.zero_right

.done:
        movem.l (sp)+,d2-d5/a2-a3
        rts
