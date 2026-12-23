; aac_cfft_mac.s
; Apollo 68080 EMAC Radix-4 IFFT (passf4pos) fuer FAAD2 cfft.c
; vasmm68k_mot -Fhunk -m68080 -opt-speed

            section code,code

            xdef    _aac_passf4pos_mac
            xdef    _aac_passf2pos_mac
            xdef    _aac_copy_complex_asm

; void aac_passf4pos_mac(uint32_t ido, uint32_t l1, const int32_t *cc,
;                        int32_t *ch, const int32_t *wa1,
;                        const int32_t *wa2, const int32_t *wa3);
_aac_passf4pos_mac:
            movem.l d2-d7/a2-a6,-(sp)
            suba.w  #32,sp
            ; 0(sp)=k_rem, 4(sp)=ido_m1, 8(sp)=wa3_ptr, 12(sp)=i_rem
            ; 16(sp)=c3_re, 20(sp)=c3_im, 24(sp)=c4_re, 28(sp)=c4_im
            ; args at 44 + 32 + 4 = 80(sp)
            move.l  80(sp),d0           ; ido
            move.l  84(sp),d1           ; l1
            movea.l 88(sp),a0           ; cc
            movea.l 92(sp),a1           ; ch

            cmpi.l  #1,d0
            bne.s   .p4_ido_gt1

            ; --- ido == 1: reine Add/Sub Butterfly-Stufe ---
            move.l  d1,d6
            lsl.l   #3,d6               ; l1 * 8 Bytes
            lea     (a1,d6.l),a2        ; ch + l1
            lea     (a2,d6.l),a3        ; ch + 2*l1
            lea     (a3,d6.l),a4        ; ch + 3*l1
            move.l  d1,d7
            subq.l  #1,d7
            blt.w   .p4_done
.p4_ido1:
            move.l  (a0),d0             ; cc0_re
            move.l  4(a0),d1            ; cc0_im
            move.l  16(a0),d2           ; cc2_re
            move.l  20(a0),d3           ; cc2_im
            move.l  d0,d4
            sub.l   d2,d4               ; t1_re
            add.l   d2,d0               ; t2_re
            move.l  d1,d5
            sub.l   d3,d5               ; t1_im
            add.l   d3,d1               ; t2_im

            move.l  8(a0),d2            ; cc1_re
            move.l  12(a0),d3           ; cc1_im
            move.l  24(a0),d6           ; cc3_re
            movea.l 28(a0),a5           ; cc3_im
            lea     32(a0),a0

            movea.l d2,a6               ; save cc1_re
            add.l   d6,d2               ; t3_re = cc1_re + cc3_re
            move.l  a5,d6               ; cc3_im
            add.l   d3,d6               ; t3_im = cc3_im + cc1_im
            move.l  a5,d3               ; cc3_im
            sub.l   -20(a0),d3          ; t4_re = cc3_im - cc1_im
            movea.l a6,a5               ; cc1_re
            suba.l  -8(a0),a5           ; t4_im = cc1_re - cc3_re

            ; ch[0]: t2_re + t3_re, t2_im + t3_im
            move.l  d0,(a1)
            add.l   d2,(a1)+
            move.l  d1,(a1)
            add.l   d6,(a1)+
            ; ch[2*l1]: t2_re - t3_re, t2_im - t3_im
            sub.l   d2,d0
            move.l  d0,(a3)+
            sub.l   d6,d1
            move.l  d1,(a3)+
            ; ch[l1]: t1_re + t4_re, t1_im + t4_im
            move.l  d4,d0
            add.l   d3,d0
            move.l  d0,(a2)+
            move.l  d5,d1
            add.l   a5,d1
            move.l  d1,(a2)+
            ; ch[3*l1]: t1_re - t4_re, t1_im - t4_im
            sub.l   d3,d4
            move.l  d4,(a4)+
            move.l  a5,d0
            sub.l   d0,d5
            move.l  d5,(a4)+
            dbra.l  d7,.p4_ido1
            bra.w   .p4_done

.p4_ido_gt1:
            dc.w    $4E7A,$281C         ; clear ACC0 (into d2, preserve d0=ido!)
            dc.w    $4E7A,$281D         ; clear ACC1 (into d2, preserve d0=ido!)

            lsl.l   #3,d0               ; d0 = ido * 8 (ido_bytes)
            move.l  d0,d6               ; d6 = ido_bytes
            move.l  d0,d7
            add.l   d7,d7               ; d7 = 2 * ido_bytes
            move.l  d6,d5
            add.l   d7,d5               ; d5 = 3 * ido_bytes

            move.l  80(sp),d2
            subq.l  #1,d2
            move.l  d2,4(sp)            ; ido - 1
            move.l  d1,d2
            subq.l  #1,d2
            blt.w   .p4_done
            move.l  d2,0(sp)            ; k_rem = l1 - 1

            mulu.l  d6,d1               ; d1 = l1 * ido_bytes
            lea     (a1,d1.l),a2        ; ch1
            lea     (a2,d1.l),a3        ; ch2
            lea     (a3,d1.l),a4        ; ch3

.p4_k_loop:
            movea.l 96(sp),a5           ; wa1
            movea.l 100(sp),a6          ; wa2
            move.l  104(sp),8(sp)       ; wa3_ptr
            move.l  4(sp),12(sp)        ; i_rem = ido - 1

.p4_i_loop:
            move.l  (a0),d0             ; cc0_re
            move.l  (a0,d7.l),d2        ; cc2_re
            move.l  d0,d1
            sub.l   d2,d1               ; t1_re
            add.l   d2,d0               ; t2_re

            move.l  4(a0),d2            ; cc0_im
            move.l  4(a0,d7.l),d3       ; cc2_im
            move.l  d2,d4
            sub.l   d3,d4               ; t1_im
            add.l   d3,d2               ; t2_im

            move.l  d0,16(sp)           ; save t2_re
            move.l  d2,20(sp)           ; save t2_im

            move.l  (a0,d6.l),d0        ; cc1_re
            move.l  (a0,d5.l),d2        ; cc3_re
            move.l  d0,d3
            sub.l   d2,d3               ; t4_im = cc1_re - cc3_re
            add.l   d2,d0               ; t3_re = cc1_re + cc3_re

            move.l  16(sp),d2           ; t2_re
            move.l  d2,(a1)
            add.l   d0,(a1)+            ; ch0_re = t2_re + t3_re
            sub.l   d0,d2               ; c3_re = t2_re - t3_re
            move.l  d2,16(sp)           ; c3_re

            move.l  4(a0,d5.l),d0       ; cc3_im
            move.l  4(a0,d6.l),d2       ; cc1_im
            addq.l  #8,a0               ; cc++
            move.l  d0,24(sp)           ; temp cc3_im
            add.l   d2,d0               ; t3_im = cc3_im + cc1_im
            move.l  24(sp),d2           ; cc3_im
            sub.l   -4(a0,d6.l),d2      ; t4_re = cc3_im - cc1_im (since a0 advanced +8, -4+8 = +4!)
            ; Check: before addq.l #8,a0, cc1_im was at 4(a0,d6.l). After +8, it is at -4(a0,d6.l). Exact!

            move.l  20(sp),d2           ; t2_im
            move.l  d2,(a1)
            add.l   d0,(a1)+            ; ch0_im = t2_im + t3_im
            sub.l   d0,d2               ; c3_im = t2_im - t3_im
            move.l  d2,20(sp)           ; c3_im

            ; Compute t4_re properly (d2 was overwritten above!):
            move.l  24(sp),d0           ; cc3_im
            sub.l   -4(a0,d6.l),d0      ; d0 = t4_re = cc3_im - cc1_im
            ; Now: d1 = t1_re, d4 = t1_im, d0 = t4_re, d3 = t4_im
            move.l  d1,d2
            sub.l   d0,d2               ; c4_re = t1_re - t4_re
            move.l  d2,24(sp)
            add.l   d0,d1               ; d1 = c2_re = t1_re + t4_re

            move.l  d4,d2
            sub.l   d3,d2               ; c4_im = t1_im - t4_im
            move.l  d2,28(sp)
            add.l   d3,d4               ; d4 = c2_im = t1_im + t4_im

            ; 1) ch1 = ComplexMult(c2_im=d4, c2_re=d1, wa1=(a5)+)
            move.l  d4,d0               ; x1 = c2_im (d1 already = c2_re)
            move.l  (a5)+,d2
            move.l  (a5)+,d3
            dc.w    $4C00,$2024         ; maac d0,d2,acc0
            dc.w    $4C01,$3024         ; maac d1,d3,acc0
            dc.w    $4C01,$2035         ; maac d1,d2,acc1
            dc.w    $4C00,$3C35         ; msac d0,d3,acc1
            dc.w    $4E7A,$081C         ; d0 = IM(ch1)
            dc.w    $4E7A,$181D         ; d1 = RE(ch1)
            move.l  d1,(a2)+
            move.l  d0,(a2)+

            ; 2) ch2 = ComplexMult(c3_im=20(sp), c3_re=16(sp), wa2=(a6)+)
            move.l  20(sp),d0
            move.l  16(sp),d1
            move.l  (a6)+,d2
            move.l  (a6)+,d3
            dc.w    $4C00,$2024
            dc.w    $4C01,$3024
            dc.w    $4C01,$2035
            dc.w    $4C00,$3C35
            dc.w    $4E7A,$081C
            dc.w    $4E7A,$181D
            move.l  d1,(a3)+
            move.l  d0,(a3)+

            ; 3) ch3 = ComplexMult(c4_im=28(sp), c4_re=24(sp), wa3=8(sp))
            move.l  28(sp),d0
            move.l  24(sp),d1
            move.l  a0,d4               ; save cc
            movea.l 8(sp),a0
            move.l  (a0)+,d2
            move.l  (a0)+,d3
            move.l  a0,8(sp)
            movea.l d4,a0               ; restore cc
            dc.w    $4C00,$2024
            dc.w    $4C01,$3024
            dc.w    $4C01,$2035
            dc.w    $4C00,$3C35
            dc.w    $4E7A,$081C
            dc.w    $4E7A,$181D
            move.l  d1,(a4)+
            move.l  d0,(a4)+

            subq.l  #1,12(sp)
            bge.w   .p4_i_loop

            ; cc += 3 * ido_bytes (since a0 already advanced by 1 * ido_bytes!)
            adda.l  d5,a0
            subq.l  #1,0(sp)
            bge.w   .p4_k_loop

.p4_done:
            adda.w  #32,sp
            movem.l (sp)+,d2-d7/a2-a6
            rts

; void aac_passf2pos_mac(uint32_t ido, uint32_t l1, const complex_t *cc,
;                        complex_t *ch, const complex_t *wa);
_aac_passf2pos_mac:
            movem.l d2-d7/a2-a3,-(sp)
            ; 8 regs = 32B + 4B ret = 36(sp)
            move.l  36(sp),d5           ; ido
            move.l  40(sp),d7           ; l1
            movea.l 44(sp),a0           ; cc
            movea.l 48(sp),a1           ; ch

            move.l  d5,d6
            lsl.l   #3,d6               ; d6 = ido_bytes = ido * 8
            move.l  d7,d1
            mulu.l  d6,d1               ; d1 = l1 * ido_bytes
            lea     (a1,d1.l),a2        ; ch1 = ch + l1 * ido_bytes

            subq.l  #1,d5               ; d5 = ido - 1
            blt.s   .p2_done
            subq.l  #1,d7               ; d7 = l1 - 1
            blt.s   .p2_done

            dc.w    $4E7A,$281C         ; clear ACC0 (into d2)
            dc.w    $4E7A,$281D         ; clear ACC1 (into d2)

.p2_k_loop:
            movea.l 52(sp),a3           ; wa
            move.l  d5,d4               ; i_rem = ido - 1
.p2_i_loop:
            move.l  (a0),d0             ; cc0_re
            move.l  (a0,d6.l),d2        ; cc1_re
            move.l  d0,d1
            sub.l   d2,d1               ; t2_re = cc0_re - cc1_re
            add.l   d2,d0
            move.l  d0,(a1)+            ; ch0_re = cc0_re + cc1_re

            move.l  4(a0),d0            ; cc0_im
            move.l  4(a0,d6.l),d3       ; cc1_im
            addq.l  #8,a0               ; cc++
            move.l  d0,d2
            add.l   d3,d2
            move.l  d2,(a1)+            ; ch0_im = cc0_im + cc1_im
            sub.l   d3,d0               ; t2_im = cc0_im - cc1_im

            move.l  (a3)+,d2            ; wa_re
            move.l  (a3)+,d3            ; wa_im
            dc.w    $4C00,$2024         ; maac d0,d2,acc0 (t2_im * wa_re)
            dc.w    $4C01,$3024         ; maac d1,d3,acc0 (t2_re * wa_im)
            dc.w    $4C01,$2035         ; maac d1,d2,acc1 (t2_re * wa_re)
            dc.w    $4C00,$3C35         ; msac d0,d3,acc1 (-t2_im * wa_im)
            dc.w    $4E7A,$081C         ; d0 = ACC0 (IM)
            dc.w    $4E7A,$181D         ; d1 = ACC1 (RE)
            move.l  d1,(a2)+
            move.l  d0,(a2)+

            dbra.l  d4,.p2_i_loop
            adda.l  d6,a0               ; cc += ido_bytes (total 2 * ido_bytes per k)
            dbra.l  d7,.p2_k_loop
.p2_done:
            movem.l (sp)+,d2-d7/a2-a3
            rts

; void aac_copy_complex_asm(complex_t *dst, const complex_t *src, uint32_t n);
_aac_copy_complex_asm:
            movem.l d2-d7/a2,-(sp)
            ; 7 regs = 28B + 4B ret = 32(sp)
            movea.l 32(sp),a0           ; dst
            movea.l 36(sp),a1           ; src
            move.l  40(sp),d0           ; n (complex_t = 8B each)
            move.l  d0,d1
            lsr.l   #2,d1               ; n / 4 (32B chunks)
            subq.l  #1,d1
            blt.s   .cc_rem
.cc_32:
            movem.l (a1)+,d2-d7/a2
            movem.l d2-d7/a2,(a0)
            move.l  (a1)+,28(a0)
            lea     32(a0),a0
            dbra.l  d1,.cc_32
.cc_rem:
            andi.l  #3,d0
            subq.l  #1,d0
            blt.s   .cc_done
.cc_8:
            move.l  (a1)+,(a0)+
            move.l  (a1)+,(a0)+
            dbra.l  d0,.cc_8
.cc_done:
            movem.l (sp)+,d2-d7/a2
            rts
            end
