; mp3_mem_asm.s
; Apollo 68080 MOVE16 (AMMX, unaligned-safe) + memset Routinen
; vasmm68k_mot -Fhunk -m68080 -opt-speed
;
; Nutzt den in 68080-db (Core 12900, bulk.c 1024/1024 pass) verifizierten
; AMMX-MOVE16-Befehl:
;   dc.w $0ed8,$5419  -> MOVE16 (a0)+,(a1)+ (16 Bytes, unaligned-safe!)
; Hinweis zu decoder_cpu.ods Row 26:
;   MOV16Count (AMMX) hat das Opcode-Format $04C0+nEA / Reg-count|$0800+EA-B
;   (z.B. $04d8,$0819 mit Count in d0), ist aber im 68080-db-Harness noch
;   nicht gegen Hardware verifiziert; daher wird hier das verifizierte $0ed8,$5419
;   mit dbf-Schleife genutzt.

            section code,code

            xdef    _memcpy
            xdef    _memmove
            xdef    _memset

; void *memcpy(void *dst, const void *src, size_t n);
_memcpy:
            movea.l 8(sp),a0            ; a0 = src
            movea.l 4(sp),a1            ; a1 = dst
            move.l  12(sp),d1           ; d1 = n
            move.l  a1,-(sp)            ; return value = dst
            tst.l   d1
            ble.s   .mc_done

            cmpi.l  #16,d1
            blt.s   .mc_small

            ; --- Verifizierter AMMX MOVE16 (a0)+,(a1)+ Burst (16B, unaligned-safe) ---
            move.l  d1,d0
            lsr.l   #4,d0               ; cnt = n / 16
            subq.l  #1,d0
.mc_m16:
            dc.w    $0ed8,$5419         ; MOVE16 (a0)+,(a1)+
            dbra.l  d0,.mc_m16

            andi.l  #15,d1              ; rest = n & 15
            beq.s   .mc_done

.mc_small:
            move.l  d1,d0
            lsr.l   #2,d0               ; rest / 4
            beq.s   .mc_bytes
            subq.l  #1,d0
.mc_4:      move.l  (a0)+,(a1)+
            dbra.l  d0,.mc_4

.mc_bytes:
            andi.l  #3,d1
            beq.s   .mc_done
            subq.l  #1,d1
.mc_1:      move.b  (a0)+,(a1)+
            dbra.l  d1,.mc_1

.mc_done:
            move.l  (sp)+,d0            ; return dst
            rts

; void *memmove(void *dst, const void *src, size_t n);
_memmove:
            movea.l 4(sp),a0            ; dst
            movea.l 8(sp),a1            ; src
            move.l  12(sp),d1           ; n
            tst.l   d1
            ble.s   .mm_ret_dst
            cmpa.l  a1,a0
            bls.w   _memcpy             ; dst <= src -> forward safe
            move.l  a1,d0
            add.l   d1,d0
            cmp.l   a0,d0
            bls.w   _memcpy             ; src + n <= dst -> forward safe

            ; Backward copy (overlapping, dst > src)
            move.l  a0,-(sp)            ; save dst for return
            adda.l  d1,a0
            adda.l  d1,a1
            move.l  d1,d0
            lsr.l   #2,d0
            beq.s   .mm_bbytes
            subq.l  #1,d0
.mm_b4:     move.l  -(a1),-(a0)
            dbf     d0,.mm_b4
.mm_bbytes:
            andi.l  #3,d1
            beq.s   .mm_bdone
            subq.l  #1,d1
.mm_b1:     move.b  -(a1),-(a0)
            dbf     d1,.mm_b1
.mm_bdone:
            move.l  (sp)+,d0
            rts
.mm_ret_dst:
            move.l  a0,d0
            rts

; void *memset(void *dst, int c, size_t n);
_memset:
            movea.l 4(sp),a0            ; dst
            move.l  8(sp),d0            ; c
            move.l  12(sp),d1           ; n
            move.l  a0,-(sp)            ; save dst for return
            tst.l   d1
            ble.s   .ms_done

            ; Replicate byte c across 32-bit d0
            andi.l  #$FF,d0
            beq.s   .ms_zero_ready
            move.l  d0,-(sp)
            move.b  3(sp),2(sp)
            move.w  2(sp),(sp)
            move.l  (sp)+,d0
.ms_zero_ready:
            cmpi.l  #32,d1
            blt.s   .ms_small

            ; Build 64-bit pattern in e0
            tst.l   d0
            bne.s   .ms_pat_nonz
            peor    e0,e0,e0
            bra.s   .ms_ammx_go
.ms_pat_nonz:
            move.l  d0,-(sp)
            move.l  d0,-(sp)
            load    (sp),e0
            addq.l  #8,sp
.ms_ammx_go:
            move.l  d1,-(sp)            ; save n
            lsr.l   #5,d1               ; n / 32
            subq.l  #1,d1
.ms_32:
            store   e0,(a0)+
            store   e0,(a0)+
            store   e0,(a0)+
            store   e0,(a0)+
            dbra.l  d1,.ms_32
            move.l  (sp)+,d1
            andi.l  #31,d1
            beq.s   .ms_done

.ms_small:
            move.l  d1,-(sp)
            lsr.l   #2,d1
            beq.s   .ms_bytes_pop
            subq.l  #1,d1
.ms_4:      move.l  d0,(a0)+
            dbf     d1,.ms_4
.ms_bytes_pop:
            move.l  (sp)+,d1
            andi.l  #3,d1
            beq.s   .ms_done
            subq.l  #1,d1
.ms_1:      move.b  d0,(a0)+
            dbf     d1,.ms_1

.ms_done:
            move.l  (sp)+,d0
            rts
