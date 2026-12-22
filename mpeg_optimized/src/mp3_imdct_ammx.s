; mp3_imdct_ammx.s
; Apollo 68080 4-wide AMMX IMDCT36 + 32-Bit Window/Overlap-Add (alle 32 Subbaender in einem Aufruf)
; vasmm68k_mot -Fhunk -m68080 -opt-speed
;
; Ersetzt die bis zu 324 skalaren MACL-Befehle der IMDCT36 durch 4-wide AMMX:
;   - Pro aktivem Subband: Zero-Tail-Skip (6, 12 oder 18 Taps) + Auto-Shift
;     (Q14 bei |in|<2.0, Q12 bei |in|<8.0, Q10 bei >=8.0) -> voller Headroom & 60+ dB SNR!
;   - AMMX-Schleife (5x pmulh + 5x paddw/psubw pro Tap) berechnet alle 18 Outputs
;     sum0[0..8] und sum1[0..8] gleichzeitig in e8..e12.
;   - Anschliessend 32-Bit Window + Overlap-Add (9x 2 MACL mit win_q31).

            section code,code

            xdef    _mp3_imdct36_all_ammx

; uint32_t mp3_imdct36_all_ammx(const int32_t in_q18[32][18],
;                                 const int16_t *imdct_ammx_q15,
;                                 const int32_t win_q31[36],
;                                 int32_t ov_ch[32][18],
;                                 int16_t ts_q12[18][32],
;                                 uint32_t ov_mask,
;                                 int s_limit);
_mp3_imdct36_all_ammx:
            movem.l d2-d7/a2-a6,-(sp)
            suba.w  #216,sp
            ; 0..143(sp)  : bis zu 18 int16_t + 2 Nullworte, Rest frei
            ; 144..159(sp): sum0[0..7] (int16_t, e8 + e9)
            ; 160..167(sp): sum0[8], sum1[8], 0, 0 (e12)
            ; 168..183(sp): sum1[0..7] (int16_t, e10 + e11)
            ; 184(sp)=s, 188(sp)=in_s, 192(sp)=ov_s, 196(sp)=ts_col
            ; 200(sp)=ov_mask, 204(sp)=s_limit, 208(sp)=Paare-1, 212(sp)=sh_in
            ; args at 44 + 216 + 4 = 264(sp)
            clr.l   184(sp)             ; s = 0
            move.l  264(sp),188(sp)     ; in_s
            move.l  276(sp),192(sp)     ; ov_s
            move.l  280(sp),196(sp)     ; ts_col
            move.l  284(sp),200(sp)     ; ov_mask
            move.l  288(sp),204(sp)     ; s_limit

            dc.w    $4E7A,$081C         ; clear ACC0
            dc.w    $4E7A,$081D         ; clear ACC1

.iaa_s_loop:
            move.l  184(sp),d0          ; s
            cmpi.l  #32,d0
            bge.w   .iaa_done

            moveq   #0,d1               ; nz0 = in[0..5]
            moveq   #0,d2               ; nz1 = in[6..11]
            moveq   #0,d3               ; nz2 = in[12..17]
            cmp.l   204(sp),d0          ; s < s_limit?
            bge.s   .iaa_nz_zero
            movea.l 188(sp),a0
            or.l    (a0)+,d1
            or.l    (a0)+,d1
            or.l    (a0)+,d1
            or.l    (a0)+,d1
            or.l    (a0)+,d1
            or.l    (a0)+,d1
            or.l    (a0)+,d2
            or.l    (a0)+,d2
            or.l    (a0)+,d2
            or.l    (a0)+,d2
            or.l    (a0)+,d2
            or.l    (a0)+,d2
            or.l    (a0)+,d3
            or.l    (a0)+,d3
            or.l    (a0)+,d3
            or.l    (a0)+,d3
            or.l    (a0)+,d3
            or.l    (a0)+,d3
            tst.l   d3
            bne.s   .iaa_set18
            tst.l   d2
            bne.s   .iaa_set12
            tst.l   d1
            beq.s   .iaa_nz_zero
            moveq   #5,d2               ; taps - 1 = 5 (6 Taps)
            bra.s   .iaa_active
.iaa_set12:
            moveq   #11,d2              ; taps - 1 = 11 (12 Taps)
            bra.s   .iaa_active
.iaa_set18:
            moveq   #17,d2              ; taps - 1 = 17 (18 Taps)
            bra.s   .iaa_active

.iaa_nz_zero:
            moveq   #1,d2
            lsl.l   d0,d2
            move.l  200(sp),d3
            btst    d0,d3
            bne.s   .iaa_flush_ov

            move.l  d0,d1
            addq.l  #1,d1
            cmp.l   204(sp),d1
            blt.w   .iaa_next_s
            lsr.l   d1,d3
            beq.w   .iaa_done
            bra.w   .iaa_next_s

.iaa_flush_ov:
            not.l   d2
            and.l   d2,200(sp)
            movea.l 192(sp),a0          ; ov_s
            movea.l 196(sp),a1          ; ts_col
            btst    #0,d0
            bne.s   .iaa_fl_odd
            moveq   #17,d2
.iaa_fl_ev:
            move.l  (a0),d3
            asr.l   #4,d3
            move.w  d3,(a1)
            clr.l   (a0)+
            lea     64(a1),a1
            dbra.l  d2,.iaa_fl_ev
            bra.w   .iaa_next_s
.iaa_fl_odd:
            moveq   #8,d2
.iaa_fl_od:
            move.l  (a0),d3
            asr.l   #4,d3
            move.w  d3,(a1)
            clr.l   (a0)+
            move.l  (a0),d3
            neg.l   d3
            asr.l   #4,d3
            move.w  d3,64(a1)
            clr.l   (a0)+
            lea     128(a1),a1
            dbra.l  d2,.iaa_fl_od
            bra.w   .iaa_next_s

.iaa_active:
            moveq   #1,d3
            lsl.l   d0,d3
            or.l    d3,200(sp)          ; mask |= (1 << s)

            ; Q14 in einem Durchgang testen und packen.
            ; d2 = Anzahl - 1 bleibt fuer den alten Pfad erhalten.
            ; d1 = Paarzaehler, d3/d6 = Werte, d4 = ODER aller Werte
            ; nach Verschiebung um +16384, d7 = Bias, a1 = Stackpuffer.
            ; d7 wird vor der Fensterung aus der Subbandnummer neu gesetzt.
            movea.l 188(sp),a0
            movea.l sp,a1
            move.l  d2,d1
            lsr.l   #1,d1               ; 6/12/18 Werte -> DBRA mit 2/5/8
            move.l  d1,208(sp)          ; Paarzaehler auch fuer AMMX sichern
            moveq   #0,d4
            move.l  #16384,d7
.iaa_q14:
            move.l  (a0)+,d3
            move.l  (a0)+,d6
            asr.l   #4,d3
            asr.l   #4,d6
            move.w  d3,(a1)+
            move.w  d6,(a1)+
            add.l   d7,d3
            add.l   d7,d6
            or.l    d3,d4
            or.l    d6,d4
            dbra.l  d1,.iaa_q14
            ; Alle x in [-262144,262143] garantieren or_abs <= $3ffff.
            ; Sonst exakt dieselbe Schiebewahl wie bisher, neu packen.
            cmpi.l  #32768,d4
            bhs.s   .iaa_general
            move.l  #4,212(sp)
            bra.w   .iaa_pad
.iaa_general:
            movea.l 188(sp),a0          ; in_s
            moveq   #0,d4               ; or_abs = 0
            move.l  d2,d1               ; d2 = taps - 1 (5, 11, 17)
.iaa_max:
            move.l  (a0)+,d3
            move.l  d3,d6
            add.l   d6,d6
            subx.l  d6,d6
            eor.l   d6,d3
            or.l    d3,d4
            dbra.l  d1,.iaa_max

            moveq   #4,d5               ; Q14 (|in| < 2.0)
            cmpi.l  #$0007FFF0,d4
            ble.s   .iaa_sh_ok
            moveq   #6,d5               ; Q12 (|in| < 8.0)
            cmpi.l  #$001FFFF0,d4
            ble.s   .iaa_sh_ok
            moveq   #8,d5               ; Q10 (|in| < 32.0)
.iaa_sh_ok:
            move.l  d5,212(sp)          ; save sh_in

            ; Speichere in_s[0..taps-1] >> sh_in als int16_t in 0(sp) (+ 2 Null-Worte Tail)
            movea.l 188(sp),a0
            movea.l sp,a1
            move.l  d2,d1
.iaa_rep:
            move.l  (a0)+,d3
            asr.l   d5,d3
            move.w  d3,(a1)+
            dbra.l  d1,.iaa_rep
.iaa_pad:
            clr.l   (a1)                ; 2 Null-Worte fuer Tail-Padding (6->8, 18->20)

            ; 4-wide AMMX IMDCT36 mit vperm-Splatting (2, 3 oder 5 Durchlaeufe!)
            movea.l 268(sp),a0          ; imdct_ammx_q15
            movea.l sp,a1               ; in_s16[0..]
            ; Tap 0 direkt in die Summen schreiben. Kein Loeschen und
            ; Addieren zu Null. e8/e9 = c0, e10/e11 = c1, e12 = beide Endwerte.
            move.l  208(sp),d2          ; 3, 6 oder 9 Paare minus eins
            load    (a1)+,e6
            vperm   #$01010101,e6,e6,e0
            pmulh   (a0)+,e0,e8
            pmulh   (a0)+,e0,e9
            pmulh   (a0)+,e0,e10
            pmulh   (a0)+,e0,e11
            pmulh   (a0)+,e0,e12
            bra.s   .iaa_second
.iaa_k:
            load    (a1)+,e6
            vperm   #$01010101,e6,e6,e0
            pmulh   (a0)+,e0,e1
            paddw   e1,e8,e8
            pmulh   (a0)+,e0,e2
            paddw   e2,e9,e9
            pmulh   (a0)+,e0,e3
            paddw   e3,e10,e10
            pmulh   (a0)+,e0,e4
            paddw   e4,e11,e11
            pmulh   (a0)+,e0,e5
            paddw   e5,e12,e12

.iaa_second:
            ; Ungerader Tap: Tabelle enthaelt -c. Subtraktion rundet nach oben.
            vperm   #$23232323,e6,e6,e0
            pmulh   (a0)+,e0,e1
            psubw   e1,e8,e8
            pmulh   (a0)+,e0,e2
            psubw   e2,e9,e9
            pmulh   (a0)+,e0,e3
            psubw   e3,e10,e10
            pmulh   (a0)+,e0,e4
            psubw   e4,e11,e11
            pmulh   (a0)+,e0,e5
            psubw   e5,e12,e12

            ; Bei 6/18 Taps endet der letzte LOAD nach zwei Nutzworten.
            ; Dann weder die Nullworte noch die zugehoerigen Koeffizienten verarbeiten.
            subq.l  #1,d2
            bmi.s   .iaa_sums
            vperm   #$45454545,e6,e6,e0
            pmulh   (a0)+,e0,e1
            paddw   e1,e8,e8
            pmulh   (a0)+,e0,e2
            paddw   e2,e9,e9
            pmulh   (a0)+,e0,e3
            paddw   e3,e10,e10
            pmulh   (a0)+,e0,e4
            paddw   e4,e11,e11
            pmulh   (a0)+,e0,e5
            paddw   e5,e12,e12

            ; Ungerader Tap: Tabelle enthaelt -c. Subtraktion rundet nach oben.
            vperm   #$67676767,e6,e6,e0
            pmulh   (a0)+,e0,e1
            psubw   e1,e8,e8
            pmulh   (a0)+,e0,e2
            psubw   e2,e9,e9
            pmulh   (a0)+,e0,e3
            psubw   e3,e10,e10
            pmulh   (a0)+,e0,e4
            psubw   e4,e11,e11
            pmulh   (a0)+,e0,e5
            psubw   e5,e12,e12
            dbra.l  d2,.iaa_k
.iaa_sums:

            lea     144(sp),a0
            store   e8,(a0)+            ; 144..151: sum0[0..3]
            store   e9,(a0)+            ; 152..159: sum0[4..7]
            store   e12,(a0)+           ; 160..167: sum0[8], sum1[8], 0, 0
            store   e10,(a0)+           ; 168..175: sum1[0..3]
            store   e11,(a0)+           ; 176..183: sum1[4..7]

            ; Window + Overlap-Add (i = 0..8, 32-Bit MACL mit win_q31)
            movea.l 272(sp),a5          ; &win_q31[0]
            lea     72(a5),a6           ; &win_q31[18]
            movea.l 192(sp),a3          ; &ov_s[0]
            lea     72(a3),a4           ; &ov_s[18]
            move.l  196(sp),d5          ; &ts[0][s]
            move.l  d5,d6
            addi.l  #17*64,d6           ; &ts[17][s] (int16_t Q11, stride 64B)
            moveq   #1,d7
            and.l   184(sp),d7          ; odd_s = s & 1
            move.l  212(sp),d2          ; sh_in
            subq.l  #1,d2               ; sh_back = sh_in - 1 (3, 5, oder 7) -> Q16!

            lea     144(sp),a0          ; sum0[0..7]
            lea     168(sp),a2          ; sum1[0..7]
            tst.l   d7
            bne.s   .iaa_win8_odd_init

            moveq   #7,d4               ; i = 0..7 (even s: 0 branches!)
.iaa_win8_ev:
            move.w  (a0)+,d0
            ext.l   d0
            asl.l   d2,d0               ; sum0[i] in Q16
            move.w  (a2)+,d1
            ext.l   d1
            asl.l   d2,d1               ; sum1[i] in Q16

            move.l  -(a6),d3
            dc.w    $4C15,$0024         ; macl (a5)+,d0,acc0
            dc.w    $4C03,$0C35         ; macl d3,d1,acc1
            dc.w    $4E7A,$081C         ; movec ACC0,d0
            dc.w    $4E7A,$381D         ; movec ACC1,d3

            add.l   (a3),d0
            add.l   -(a4),d3
            asr.l   #4,d0
            asr.l   #4,d3
            movea.l d5,a1
            move.w  d0,(a1)
            addi.l  #64,d5
            movea.l d6,a1
            move.w  d3,(a1)
            subi.l  #64,d6

            dc.w    $4C2D,$1024,72      ; macl 72(a5),d1,acc0
            dc.w    $4C2E,$1035,72      ; macl 72(a6),d1,acc1
            dc.w    $4E7A,$081C
            dc.w    $4E7A,$181D
            move.l  d0,(a3)+
            move.l  d1,(a4)
            addq.l  #4,a5
            dbra.l  d4,.iaa_win8_ev
            bra.w   .iaa_win_i8

.iaa_win8_odd_init:
            moveq   #3,d4               ; 4 Paare (i = 0/1, 2/3, 4/5, 6/7) -> 0 Branches!
.iaa_win8_od:
            ; --- gerades i (neg.l d3) ---
            move.w  (a0)+,d0
            ext.l   d0
            asl.l   d2,d0
            move.w  (a2)+,d1
            ext.l   d1
            asl.l   d2,d1
            move.l  -(a6),d3
            dc.w    $4C15,$0024
            dc.w    $4C03,$0C35
            dc.w    $4E7A,$081C
            dc.w    $4E7A,$381D
            add.l   (a3),d0
            add.l   -(a4),d3
            neg.l   d3
            asr.l   #4,d0
            asr.l   #4,d3
            movea.l d5,a1
            move.w  d0,(a1)
            addi.l  #64,d5
            movea.l d6,a1
            move.w  d3,(a1)
            subi.l  #64,d6
            dc.w    $4C2D,$1024,72
            dc.w    $4C2E,$1035,72
            dc.w    $4E7A,$081C
            dc.w    $4E7A,$181D
            move.l  d0,(a3)+
            move.l  d1,(a4)
            addq.l  #4,a5

            ; --- ungerades i (neg.l d0) ---
            move.w  (a0)+,d0
            ext.l   d0
            asl.l   d2,d0
            move.w  (a2)+,d1
            ext.l   d1
            asl.l   d2,d1
            move.l  -(a6),d3
            dc.w    $4C15,$0024
            dc.w    $4C03,$0C35
            dc.w    $4E7A,$081C
            dc.w    $4E7A,$381D
            add.l   (a3),d0
            add.l   -(a4),d3
            neg.l   d0
            asr.l   #4,d0
            asr.l   #4,d3
            movea.l d5,a1
            move.w  d0,(a1)
            addi.l  #64,d5
            movea.l d6,a1
            move.w  d3,(a1)
            subi.l  #64,d6
            dc.w    $4C2D,$1024,72
            dc.w    $4C2E,$1035,72
            dc.w    $4E7A,$081C
            dc.w    $4E7A,$181D
            move.l  d0,(a3)+
            move.l  d1,(a4)
            addq.l  #4,a5
            dbra.l  d4,.iaa_win8_od

.iaa_win_i8:

            ; 9. Iteration (i = 8: sum0[8] bei 160(sp), sum1[8] bei 162(sp))
            move.w  160(sp),d0
            ext.l   d0
            asl.l   d2,d0
            move.w  162(sp),d1
            ext.l   d1
            asl.l   d2,d1

            move.l  -(a6),d3
            dc.w    $4C15,$0024
            dc.w    $4C03,$0C35
            dc.w    $4E7A,$081C
            dc.w    $4E7A,$381D

            add.l   (a3),d0
            add.l   -(a4),d3
            tst.l   d7
            beq.s   .iaa_nneg8
            ; i = 8 (even): negate hi (d3)!
            neg.l   d3
.iaa_nneg8:
            asr.l   #4,d0
            asr.l   #4,d3
            movea.l d5,a1
            move.w  d0,(a1)
            movea.l d6,a1
            move.w  d3,(a1)

            dc.w    $4C2D,$1024,72
            dc.w    $4C2E,$1035,72
            dc.w    $4E7A,$081C
            dc.w    $4E7A,$181D
            move.l  d0,(a3)+
            move.l  d1,(a4)

.iaa_next_s:
            addq.l  #1,184(sp)
            addi.l  #72,188(sp)
            addi.l  #72,192(sp)
            addq.l  #2,196(sp)
            bra.w   .iaa_s_loop

.iaa_done:
            move.l  200(sp),d0
            adda.w  #216,sp
            movem.l (sp)+,d2-d7/a2-a6
            rts
            end
