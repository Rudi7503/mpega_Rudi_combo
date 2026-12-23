; vorbis_floor1_asm.s - Fast 68080 Bresenham floor1 render_line()
; Bit-exact replacement for Tremor floor1.c render_line() using MULT31_SHIFT15
; with zero-bin skip and indexed LUT access.
;
; void vorbis_render_line_asm(int n, int x0, int x1, int y0, int y1,
;                             ogg_int32_t *d, const ogg_int32_t *lut);
;   4(sp)  = n
;   8(sp)  = x0
;   12(sp) = x1
;   16(sp) = y0
;   20(sp) = y1
;   24(sp) = d
;   28(sp) = lut (FLOOR_fromdB_LOOKUP)

        XDEF    _vorbis_render_line_asm

        section .text,code

_vorbis_render_line_asm:
        movem.l d2-d7/a2,-(sp)
        ; 7 regs = 28B + 4B ret = 32(sp)
        move.l  32(sp),d0       ; n
        move.l  36(sp),d1       ; x0
        move.l  40(sp),d2       ; x1
        cmp.l   d2,d0
        ble.s   .n_ok
        move.l  d2,d0           ; if (n > x1) n = x1
.n_ok:
        sub.l   d1,d0           ; count = n - x0
        ble.s   .done           ; nothing to do

        move.l  44(sp),d3       ; y = y0
        move.l  48(sp),d4       ; dy = y1 - y0
        sub.l   d3,d4
        sub.l   d1,d2           ; adx = x1 - x0 (always > 0)

        ; a0 = &d[x0], a1 = lut
        movea.l 52(sp),a0
        lsl.l   #2,d1
        adda.l  d1,a0
        movea.l 56(sp),a1

        ; base = dy / adx, rem = dy % adx
        move.l  d4,d5
        divs.l  d2,d5           ; d5 = base = dy / adx
        move.l  d5,d6
        muls.l  d2,d6           ; d6 = base * adx
        move.l  d4,d7
        sub.l   d6,d7           ; d7 = dy - base*adx (signed remainder)
        bpl.s   .rem_pos
        neg.l   d7              ; d7 = ady = |rem|
.rem_pos:
        ; sy = (dy < 0) ? base - 1 : base + 1
        move.l  d5,d6
        tst.l   d4
        bmi.s   .dy_neg
        addq.l  #1,d6
        bra.s   .sy_ok
.dy_neg:
        subq.l  #1,d6
.sy_ok:
        ; Registers in loop:
        ;   a0 = dp (&d[x]), a1 = lut
        ;   d0 = count - 1 (dbf)
        ;   d1 = err (starts 0)
        ;   d2 = adx
        ;   d3 = y
        ;   d4 = scratch (sample)
        ;   d5 = base
        ;   d6 = sy
        ;   d7 = ady
        ;   a2 = scratch (mult hi)
        subq.l  #1,d0
        ; First pixel (no error update)
        move.l  (a0),d4
        beq.s   .first_skip
        muls.l  0(a1,d3.l*4),d1:d4
        bra.s   .first_done

.first_skip:
        addq.l  #4,a0
        subq.w  #1,d0
        blt.s   .done
        moveq   #0,d1
        bra.s   .loop_entry

.first_done:
        ; d1 = hi, d4 = lo
        lsl.l   #1,d4
        roxl.l  #1,d1
        swap    d1
        swap    d4
        move.w  d4,d1
        move.l  d1,(a0)+
        subq.w  #1,d0
        blt.s   .done
        moveq   #0,d1

.loop_entry:
        movea.l d7,a2           ; a2 = ady
.loop:
        add.l   a2,d1           ; err += ady
        cmp.l   d2,d1
        blt.s   .no_step
        sub.l   d2,d1           ; err -= adx
        add.l   d6,d3           ; y += sy
        bra.s   .do_pix
.no_step:
        add.l   d5,d3           ; y += base
.do_pix:
        move.l  (a0),d4
        beq.s   .skip_pix
        muls.l  0(a1,d3.l*4),d7:d4
        lsl.l   #1,d4
        roxl.l  #1,d7
        swap    d7
        swap    d4
        move.w  d4,d7
        move.l  d7,(a0)+
        dbra    d0,.loop
        bra.s   .done
.skip_pix:
        addq.l  #4,a0
        dbra    d0,.loop

.done:
        movem.l (sp)+,d2-d7/a2
        rts
