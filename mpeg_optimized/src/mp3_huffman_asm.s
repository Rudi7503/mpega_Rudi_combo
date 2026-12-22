; mp3_huffman_asm.s
; Apollo 68080 ASM Fast-Path fuer MP3-Huffman big_values & count1 Dekodierung
; vasmm68k_mot -Fhunk -m68080 -opt-speed
;
; Optimierungsprinzip:
;   - Bitstream-Position (d4 = bit_off) und Ausgabepuffer (a1 = is_cur) bleiben
;     waehrend der gesamten Schleife fest in CPU-Registern.
;   - Pro Paar wird ein Big-Endian 32-Bit-Wort geladen und um (bit_off & 7) nach
;     links geschoben (MSB-buendig in d1).
;   - Die obersten 9 Bits (w >> 23) indizieren die gepackte 16-Bit-LUT (a3):
;     * Laenge 1..9 unten: x vorzeichenbehaftet in 15..8, y in 7..4.
;     * Unteres Nibble gleich 0: Bits 15..12 = hlen (1..9), 11..8 = x, 7..4 = y.
;       Vorzeichenbit (und optional linbits) werden direkt aus d1 extrahiert.
;     * Wert == $ffff: Sub-Range-Suche in entries[sub_s[prefix] .. sub_e[prefix]-1].
;   - _mp3_huff_c1_fast_asm dekodiert 4er-Tupel (v,w,x,y in {-1,0,+1}) fuer Region
;     count1 (Tabellen A und B via gepackter 10-Bit-LUT mit Vorzeichen).

            section code,code

            xdef    _mp3_huff_big_fast_asm
            xdef    _mp3_huff_c1_fast_asm

; uint32_t mp3_huff_big_fast_asm(
;     const uint8_t *buf,        /*  48(sp) */
;     uint32_t bit_off,          /*  52(sp) */
;     uint32_t fast_end,         /*  56(sp) (end_bit - 32) */
;     int32_t *is_cur,           /*  60(sp) */
;     int32_t *is_end,           /*  64(sp) */
;     const MP3HuffEntry *entries,/* 68(sp) */
;     const int16_t *lut,        /*  72(sp) */
;     const uint16_t *sub_s,     /*  76(sp) */
;     const uint16_t *sub_e,     /*  80(sp) */
;     int linbits,               /*  84(sp) */
;     int32_t **is_out,          /*  88(sp) */
;     int *not_found_out         /*  92(sp) */
; );
_mp3_huff_big_fast_asm:
            movem.l d2-d7/a2-a6,-(sp)
            ; 11 regs = 44 bytes + 4B ret = 48(sp)
            movea.l 48(sp),a0           ; a0 = buf
            move.l  52(sp),d4           ; d4 = bit_off
            move.l  56(sp),d5           ; d5 = fast_end
            movea.l 60(sp),a1           ; a1 = is_cur
            movea.l 64(sp),a6           ; a6 = is_end
            movea.l 68(sp),a2           ; a2 = entries
            movea.l 72(sp),a3           ; a3 = lut
            move.l  84(sp),d7           ; d7 = linbits
            movea.l 92(sp),a5
            clr.l   (a5)                ; *not_found_out = 0

.big_loop:
            cmpa.l  a6,a1               ; is_cur >= is_end?
            bge.w   .big_done
            cmp.l   d5,d4               ; bit_off > fast_end?
            bhi.w   .big_done

            move.l  d4,d0
            lsr.l   #3,d0               ; byte_idx
            move.l  (a0,d0.l),d1        ; big-endian 32-bit load
            moveq   #7,d2
            and.l   d4,d2
            lsl.l   d2,d1               ; w = word << (bit_off & 7)

            move.l  d1,d0
            moveq   #23,d2
            lsr.l   d2,d0               ; prefix = w >> 23
            add.l   d0,d0               ; prefix * 2
            move.w  (a3,d0.l),d3        ; $ffff = Untertabelle, sonst Paar
            cmpi.w  #-1,d3
            beq.w   .big_sub
            ; Die unteren vier Bits enthalten bei kurzen Paaren
            ; bereits die Gesamtlaenge einschliesslich Vorzeichen.
            moveq   #15,d2
            and.w   d3,d2
            beq.s   .unsigned_pair
            add.l   d2,d4
            move.w  d3,d0
            asr.w   #8,d0               ; x aus dem oberen Byte
            ext.l   d0
            asr.b   #4,d3               ; y aus Bit 7..4
            extb.l  d3
            move.l  d0,(a1)+
            move.l  d3,(a1)+
            bra.w   .big_loop
.unsigned_pair:

            ; Fast packed hit: extract hlen (d2), x (d0), y (d3) with zero struct loads!
            move.w  d3,d2
            moveq   #12,d0
            lsr.w   d0,d2               ; d2 = hlen (1..9)
            add.l   d2,d4               ; bit_off += hlen
            lsl.l   d2,d1               ; w <<= hlen

            ; d0=x, d3=y. d1 still contains at least 16 valid bits.
            ; Tables with linbits only need the reload path on escape 15.
            move.w  d3,d0
            lsr.w   #8,d0
            andi.l  #15,d0
            lsr.w   #4,d3
            andi.l  #15,d3
            tst.l   d7
            beq.s   .packed_signs
            cmpi.l  #15,d0
            beq.w   .big_linbits_vals
            cmpi.l  #15,d3
            beq.w   .big_linbits_vals
.packed_signs:
            tst.l   d0
            beq.s   .bpx_zero
            tst.l   d1
            bpl.s   .bpx_pos
            neg.l   d0
.bpx_pos:   add.l   d1,d1
            addq.l  #1,d4
.bpx_zero:  move.l  d0,(a1)+

            tst.l   d3
            beq.s   .bpy_zero
            tst.l   d1
            bpl.s   .bpy_pos
            neg.l   d3
.bpy_pos:   addq.l  #1,d4
.bpy_zero:  move.l  d3,(a1)+
            bra.w   .big_loop

.big_sub:
            movea.l 76(sp),a4           ; sub_s
            moveq   #0,d2
            move.w  (a4,d0.l),d2        ; s
            movea.l 80(sp),a4           ; sub_e
            moveq   #0,d3
            move.w  (a4,d0.l),d3        ; en
            sub.l   d2,d3               ; count = en - s
            ble.s   .big_not_found
            subq.l  #1,d3
            move.l  d2,d0
            add.l   d0,d0
            add.l   d0,d2
            add.l   d2,d2
            lea     (a2,d2.l),a4        ; &entries[s]
.big_sub_loop:
            moveq   #0,d2
            move.b  2(a4),d2            ; cand->hlen
            moveq   #32,d0
            sub.l   d2,d0
            move.l  d1,d6
            lsr.l   d0,d6               ; w >> (32 - hlen)
            moveq   #0,d0
            move.w  (a4),d0             ; cand->code
            cmp.l   d0,d6
            beq.s   .big_sub_hit
            addq.l  #6,a4
            dbf     d3,.big_sub_loop

.big_not_found:
            movea.l 92(sp),a5
            moveq   #1,d0
            move.l  d0,(a5)             ; *not_found_out = 1
            bra.w   .big_done

.big_sub_hit:
            add.l   d2,d4               ; bit_off += hlen
            lsl.l   d2,d1               ; w <<= hlen

.big_got_entry:
            tst.l   d7                  ; linbits == 0?
            bne.s   .big_linbits

            cmpi.l  #23,d2              ; hlen <= 23?
            bhi.s   .big_reload_signs

            moveq   #0,d0
            move.b  3(a4),d0            ; x
            beq.s   .bx_zero
            tst.l   d1
            bpl.s   .bx_pos
            neg.l   d0
.bx_pos:    add.l   d1,d1
            addq.l  #1,d4
.bx_zero:   move.l  d0,(a1)+

            moveq   #0,d0
            move.b  4(a4),d0            ; y
            beq.s   .by_zero
            tst.l   d1
            bpl.s   .by_pos
            neg.l   d0
.by_pos:    addq.l  #1,d4
.by_zero:   move.l  d0,(a1)+
            bra.w   .big_loop

.big_reload_signs:
            moveq   #0,d0
            move.b  3(a4),d0            ; x
            beq.s   .brx_zero
            move.l  d4,d2
            lsr.l   #3,d2
            move.l  (a0,d2.l),d1
            moveq   #7,d2
            and.l   d4,d2
            lsl.l   d2,d1
            addq.l  #1,d4
            tst.l   d1
            bpl.s   .brx_zero
            neg.l   d0
.brx_zero:  move.l  d0,(a1)+

            moveq   #0,d0
            move.b  4(a4),d0            ; y
            beq.s   .bry_zero
            move.l  d4,d2
            lsr.l   #3,d2
            move.l  (a0,d2.l),d1
            moveq   #7,d2
            and.l   d4,d2
            lsl.l   d2,d1
            addq.l  #1,d4
            tst.l   d1
            bpl.s   .bry_zero
            neg.l   d0
.bry_zero:  move.l  d0,(a1)+
            bra.w   .big_loop

.big_linbits:
            moveq   #0,d0
            move.b  3(a4),d0            ; x
            moveq   #0,d3
            move.b  4(a4),d3            ; y
.big_linbits_vals:
            cmpi.l  #15,d0
            bne.s   .blx_nosat
            move.l  d4,d2
            lsr.l   #3,d2
            move.l  (a0,d2.l),d1
            moveq   #7,d2
            and.l   d4,d2
            lsl.l   d2,d1
            moveq   #32,d2
            sub.l   d7,d2
            lsr.l   d2,d1
            add.l   d1,d0
            add.l   d7,d4
.blx_nosat:
            tst.l   d0
            beq.s   .blx_zero
            move.l  d4,d2
            lsr.l   #3,d2
            move.l  (a0,d2.l),d1
            moveq   #7,d2
            and.l   d4,d2
            lsl.l   d2,d1
            addq.l  #1,d4
            tst.l   d1
            bpl.s   .blx_zero
            neg.l   d0
.blx_zero:  move.l  d0,(a1)+

            move.l  d3,d0               ; y
            cmpi.l  #15,d0
            bne.s   .bly_nosat
            move.l  d4,d2
            lsr.l   #3,d2
            move.l  (a0,d2.l),d1
            moveq   #7,d2
            and.l   d4,d2
            lsl.l   d2,d1
            moveq   #32,d2
            sub.l   d7,d2
            lsr.l   d2,d1
            add.l   d1,d0
            add.l   d7,d4
.bly_nosat:
            tst.l   d0
            beq.s   .bly_zero
            move.l  d4,d2
            lsr.l   #3,d2
            move.l  (a0,d2.l),d1
            moveq   #7,d2
            and.l   d4,d2
            lsl.l   d2,d1
            addq.l  #1,d4
            tst.l   d1
            bpl.s   .bly_zero
            neg.l   d0
.bly_zero:  move.l  d0,(a1)+
            bra.w   .big_loop

.big_done:
            movea.l 88(sp),a5
            move.l  a1,(a5)             ; *is_out = is_cur
            move.l  d4,d0               ; return bit_off
            movem.l (sp)+,d2-d7/a2-a6
            rts


; count1: Tabellen 32/33, maximal sechs Codebits und vier Vorzeichen.
; a0 = Bitstrom, a1 = Ziel, a2 = letzte erlaubte Startadresse
; a3 = Praefixtabelle, a4 = 81 Quadrupel, a5 = Ausgabezeiger
; d4 = Bitposition, d5 = letzte sichere Position, d6 = Schiebeweite
; d0..d3 = temporaer, e0/e1 = vier dekodierte 32-Bit-Werte
_mp3_huff_c1_fast_asm:
            movea.l 4(sp),a0
            movea.l 16(sp),a1
            movem.l d2-d7/a2-a6,-(sp)
            move.l  52(sp),d4
            move.l  56(sp),d5
            movea.l 64(sp),a2
            movea.l 68(sp),a3
            movea.l 72(sp),a4
            movea.l 76(sp),a5
            moveq   #22,d6
.c1_loop:
            cmpa.l  a2,a1
            bhi.s   .c1_done
            cmp.l   d5,d4
            bhi.s   .c1_done
            move.l  d4,d0
            lsr.l   #3,d0
            move.l  (a0,d0.l),d1
            moveq   #7,d2
            and.l   d4,d2
            lsl.l   d2,d1
            lsr.l   d6,d1               ; 10 Bit inklusive Vorzeichen
            add.l   d1,d1
            move.w  (a3,d1.l),d3
            moveq   #15,d2
            and.w   d3,d2
            beq.s   .c1_done            ; kein Fortschritt: zur C-Routine
            add.l   d2,d4
            andi.w  #$fff0,d3           ; Byteoffset 0..1280
            lea     (a4,d3.w),a6
            load    (a6)+,e0
            load    (a6),e1
            store   e0,(a1)+
            store   e1,(a1)+
            bra.s   .c1_loop
.c1_done:
            move.l  a1,(a5)
            move.l  d4,d0
            movem.l (sp)+,d2-d7/a2-a6
            rts
            end
