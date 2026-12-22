#include "mp3_def.h"
#include "mp3_huffman_tables.h"
#include "mp3_huff_lut.h"
#include <string.h>

#ifdef __AMIGA__
extern uint32_t mp3_huff_big_fast_asm(
    const uint8_t *buf, uint32_t bit_off, uint32_t fast_end,
    int32_t *is_cur, int32_t *is_end,
    const MP3HuffEntry *entries, const int16_t *lut,
    const uint16_t *sub_s, const uint16_t *sub_e,
    int linbits, int32_t **is_out, int *not_found_out);

extern uint32_t mp3_huff_c1_fast_asm(
    const uint8_t *buf, uint32_t bit_off, uint32_t fast_end,
    int32_t *is_cur, int32_t *is_end,
    const uint16_t *prefix, const int32_t values[81][4],
    int32_t **is_out);
#endif

const MP3HuffTable *mp3_get_huffman_table(int table_idx)
{
    if (table_idx < 0 || table_idx > 33) {
        return NULL;
    }
    if (table_idx <= 10) {
        return &mp3_huff_t0_10[table_idx];
    }
    if (table_idx <= 20) {
        return &mp3_huff_t11_20[table_idx - 11];
    }
    return &mp3_huff_t21_33[table_idx - 21];
}

static inline uint32_t br_peek_bits(const BitReader *br, int num_bits)
{
    if (num_bits <= 0) {
        return 0;
    }
    uint32_t bit_off = br->bit_offset;
    uint32_t byte_idx = bit_off >> 3;
    int shift = (int)(bit_off & 7);
    if (num_bits <= 25) {
        const uint8_t *p = br->buffer + byte_idx;
#ifdef __m68k__
        uint32_t word = *(const uint32_t *)p;
#else
        uint32_t word = ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) |
                        ((uint32_t)p[2] << 8)  | (uint32_t)p[3];
#endif
        word <<= shift;
        return word >> (32 - num_bits);
    }
    int bit_rem = 8 - shift;
    uint32_t val = 0;
    int bits_left = num_bits;
    while (bits_left > 0) {
        uint8_t b = br->buffer[byte_idx++];
        int take = bits_left < bit_rem ? bits_left : bit_rem;
        int bshift = bit_rem - take;
        uint32_t mask = (1U << take) - 1U;
        uint32_t part = (b >> bshift) & mask;
        val = (val << take) | part;
        bits_left -= take;
        bit_rem = 8;
    }
    return val;
}

static inline uint32_t fast_load_be32(const uint8_t *buf, uint32_t bit_off)
{
    const uint8_t *p = buf + (bit_off >> 3);
#ifdef __m68k__
    uint32_t word = *(const uint32_t *)p;
#else
    uint32_t word = ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) |
                    ((uint32_t)p[2] << 8)  | (uint32_t)p[3];
#endif
    return word << (bit_off & 7);
}

static inline uint32_t br_get_bits(BitReader *br, int num_bits)
{
    uint32_t val = br_peek_bits(br, num_bits);
    br->bit_offset += num_bits;
    return val;
}

int huffman_decode_granule(BitReader *br, GranuleInfo *gi, int32_t is[576])
{
    if (!g_huff_lut_ready) {
        init_huff_fast_lut();
    }
    uint32_t start_bit = br->bit_offset;
    uint32_t end_bit = start_bit + (uint32_t)gi->part2_3_length;
    if (end_bit > br->size_in_bits) {
        end_bit = br->size_in_bits;
    }

    static const uint8_t slen1[16] = {0,0,0,0,3,1,1,1,2,2,2,3,3,3,4,4};
    static const uint8_t slen2[16] = {0,1,2,3,0,1,2,3,1,2,3,1,2,3,2,3};

    static const int sfBandIndex_l[3][23] = {
        {0,4,8,12,16,20,24,30,36,44,52,62,74,90,110,134,162,196,238,288,342,418,576},
        {0,4,8,12,16,20,24,30,36,42,50,60,72,88,106,128,156,190,230,276,330,384,576},
        {0,4,8,12,16,20,24,30,36,44,54,66,82,102,126,156,194,240,296,364,448,550,576}
    };

    int sri = (gi->sample_rate_idx >= 0 && gi->sample_rate_idx <= 2) ? gi->sample_rate_idx : 0;

    /* 4. Decode scalefactors (part2) via fast local 32-bit bitreader */
    const uint8_t *sf_p = br->buffer + (br->bit_offset >> 3);
    const uint8_t *sf_end = br->buffer + ((br->size_in_bits + 7U) >> 3);
    uint32_t sf_buf = (sf_p < sf_end) ? (uint32_t)(*sf_p++) : 0U;
    int sf_cnt = 8 - (int)(br->bit_offset & 7U);
    sf_buf &= (1U << sf_cnt) - 1U;

#define SF_READ(n, mask, dst) do { \
    if (sf_cnt < (n)) { sf_buf = (sf_buf << 8) | ((sf_p < sf_end) ? *sf_p++ : 0U); sf_cnt += 8; } \
    sf_cnt -= (n); \
    (dst) = (int)((sf_buf >> sf_cnt) & (mask)); \
} while (0)

    if (gi->window_switching_flag && gi->block_type == 2) {
        int scfsi_idx = gi->scalefac_compress & 15;
        int s1 = slen1[scfsi_idx];
        int s2 = slen2[scfsi_idx];
        uint32_t m1 = (1U << s1) - 1U;
        uint32_t m2 = (1U << s2) - 1U;

        if (gi->mixed_block_flag) {
            int sfb;
            if (s1) {
                for (sfb = 0; sfb < 8; sfb++) SF_READ(s1, m1, gi->scalefac_l[sfb]);
                for (sfb = 3; sfb < 6; sfb++) {
                    SF_READ(s1, m1, gi->scalefac_s[sfb][0]);
                    SF_READ(s1, m1, gi->scalefac_s[sfb][1]);
                    SF_READ(s1, m1, gi->scalefac_s[sfb][2]);
                }
            } else {
                for (sfb = 0; sfb < 8; sfb++) gi->scalefac_l[sfb] = 0;
                for (sfb = 3; sfb < 6; sfb++) {
                    gi->scalefac_s[sfb][0] = gi->scalefac_s[sfb][1] = gi->scalefac_s[sfb][2] = 0;
                }
            }
            if (s2) {
                for (sfb = 6; sfb < 12; sfb++) {
                    SF_READ(s2, m2, gi->scalefac_s[sfb][0]);
                    SF_READ(s2, m2, gi->scalefac_s[sfb][1]);
                    SF_READ(s2, m2, gi->scalefac_s[sfb][2]);
                }
            } else {
                for (sfb = 6; sfb < 12; sfb++) {
                    gi->scalefac_s[sfb][0] = gi->scalefac_s[sfb][1] = gi->scalefac_s[sfb][2] = 0;
                }
            }
            gi->scalefac_s[12][0] = gi->scalefac_s[12][1] = gi->scalefac_s[12][2] = 0;
        } else {
            int sfb;
            if (s1) {
                for (sfb = 0; sfb < 6; sfb++) {
                    SF_READ(s1, m1, gi->scalefac_s[sfb][0]);
                    SF_READ(s1, m1, gi->scalefac_s[sfb][1]);
                    SF_READ(s1, m1, gi->scalefac_s[sfb][2]);
                }
            } else {
                for (sfb = 0; sfb < 6; sfb++) {
                    gi->scalefac_s[sfb][0] = gi->scalefac_s[sfb][1] = gi->scalefac_s[sfb][2] = 0;
                }
            }
            if (s2) {
                for (sfb = 6; sfb < 12; sfb++) {
                    SF_READ(s2, m2, gi->scalefac_s[sfb][0]);
                    SF_READ(s2, m2, gi->scalefac_s[sfb][1]);
                    SF_READ(s2, m2, gi->scalefac_s[sfb][2]);
                }
            } else {
                for (sfb = 6; sfb < 12; sfb++) {
                    gi->scalefac_s[sfb][0] = gi->scalefac_s[sfb][1] = gi->scalefac_s[sfb][2] = 0;
                }
            }
            gi->scalefac_s[12][0] = gi->scalefac_s[12][1] = gi->scalefac_s[12][2] = 0;
        }
    } else {
        int scfsi_idx = gi->scalefac_compress & 15;
        int slen1_val = slen1[scfsi_idx];
        int slen2_val = slen2[scfsi_idx];
        static const uint8_t sfb_start[5] = {0, 6, 11, 16, 21};
        int gr0 = (gi->granule_idx == 0);
        int b;

        for (b = 0; b < 4; b++) {
            if (gr0 || gi->scfsi_band[b] == 0) {
                int slen = (b < 2) ? slen1_val : slen2_val;
                int sfb_end = sfb_start[b + 1];
                int sfb = sfb_start[b];
                if (slen) {
                    uint32_t mask = (1U << slen) - 1U;
                    for (; sfb < sfb_end; sfb++) {
                        SF_READ(slen, mask, gi->scalefac_l[sfb]);
                    }
                } else {
                    for (; sfb < sfb_end; sfb++) {
                        gi->scalefac_l[sfb] = 0;
                    }
                }
            }
        }
        gi->scalefac_l[21] = 0;
        gi->scalefac_l[22] = 0;
    }
#undef SF_READ
    br->bit_offset = (uint32_t)((sf_p - br->buffer) * 8 - sf_cnt);
    if (br->bit_offset > end_bit) br->bit_offset = end_bit;

    /* 5. Compute region1_start and region2_start */
    int region1_start, region2_start;
    /* MPEG-1 switched blocks (start, short and stop) transmit only
       two codebooks. The second covers all pairs after line 35. */
    if (gi->window_switching_flag) {
        region1_start = 36;
        region2_start = 576;
    } else {
        int r1_idx = gi->region0_count + 1;
        int r2_idx = r1_idx + gi->region1_count + 1;
        if (r1_idx > 22) r1_idx = 22;
        if (r2_idx > 22) r2_idx = 22;
        region1_start = sfBandIndex_l[sri][r1_idx];
        region2_start = sfBandIndex_l[sri][r2_idx];
    }

    /* 6. Decode big_values across the 3 regions (no per-pair table lookup) */
    int big_values = gi->big_values * 2;
    if (big_values > 576) {
        big_values = 576;
    }
    int reg_ends[3];
    reg_ends[0] = (region1_start < big_values) ? region1_start : big_values;
    reg_ends[1] = (region2_start < big_values) ? region2_start : big_values;
    reg_ends[2] = big_values;

    const uint8_t *buf = br->buffer;
    uint32_t bit_off = br->bit_offset;
    int i = 0;

    for (int r = 0; r < 3 && i < big_values && bit_off < end_bit; r++) {
        int reg_end = reg_ends[r];
        if (i >= reg_end) continue;
        int table_idx = gi->table_select[r];
        /* Table 0 codes zero pairs without consuming bits. Later regions
           still use their own tables at the same bit position. */
        if (table_idx == 0) {
            memset(is + i, 0, (size_t)(reg_end - i) * sizeof(*is));
            i = reg_end;
            continue;
        }
        const MP3HuffTable *table = mp3_get_huffman_table(table_idx);
        if (!table || !table->entries) {
            break;
        }
        const MP3HuffEntry *entries = table->entries;
        const int16_t *lut = g_huff_lut[table_idx];
#ifdef __AMIGA__
        const int16_t *packed_lut = g_huff_packed_lut[table_idx];
#endif
        const uint16_t *sub_s = g_huff_sub_start[table_idx];
        const uint16_t *sub_e = g_huff_sub_end[table_idx];
        int linbits = table->linbits;

#ifdef __AMIGA__
        uint32_t margin = (linbits == 0) ? 20U : 32U;
        if (end_bit >= margin && bit_off <= end_bit - margin && i < reg_end) {
            int32_t *is_out = &is[i];
            int nf = 0;
            bit_off = mp3_huff_big_fast_asm(
                buf, bit_off, end_bit - margin,
                &is[i], &is[reg_end],
                entries, packed_lut, sub_s, sub_e,
                linbits, &is_out, &nf);
            i = (int)(is_out - is);
            if (nf) {
                r = 3;
                break;
            }
        }
#else
        /* Fast path: >= 32 bits remaining, so fast_load_be32 & hlen<=24+2 signs are always in-bounds */
        while (i < reg_end && bit_off + 32 <= end_bit) {
            uint32_t w = fast_load_be32(buf, bit_off);
            uint32_t prefix = w >> (32 - HUFF_BITS);
            int16_t hit = lut[prefix];
            const MP3HuffEntry *e = NULL;

            if (hit >= 0) {
                e = &entries[hit];
                bit_off += e->hlen;
                w <<= e->hlen;
            } else {
                uint16_t s = sub_s[prefix];
                uint16_t en = sub_e[prefix];
                for (uint16_t idx = s; idx < en; idx++) {
                    const MP3HuffEntry *cand = &entries[idx];
                    if ((w >> (32 - cand->hlen)) == cand->code) {
                        bit_off += cand->hlen;
                        w <<= cand->hlen;
                        e = cand;
                        break;
                    }
                }
                if (!e) {
                    r = 3;
                    break;
                }
            }

            int x = e->x;
            int y = e->y;

            if (linbits == 0) {
                if (e->hlen <= 23) {
                    if (x != 0) {
                        if ((int32_t)w < 0) x = -x;
                        w <<= 1;
                        bit_off++;
                    }
                    if (y != 0) {
                        if ((int32_t)w < 0) y = -y;
                        bit_off++;
                    }
                } else {
                    if (x != 0) {
                        uint32_t sb = fast_load_be32(buf, bit_off);
                        bit_off++;
                        if ((int32_t)sb < 0) x = -x;
                    }
                    if (y != 0) {
                        uint32_t sb = fast_load_be32(buf, bit_off);
                        bit_off++;
                        if ((int32_t)sb < 0) y = -y;
                    }
                }
            } else {
                if (x == 15) {
                    uint32_t lb = fast_load_be32(buf, bit_off);
                    x += (int)(lb >> (32 - linbits));
                    bit_off += (uint32_t)linbits;
                }
                if (x != 0) {
                    uint32_t sb = fast_load_be32(buf, bit_off);
                    bit_off++;
                    if ((int32_t)sb < 0) x = -x;
                }
                if (y == 15) {
                    uint32_t lb = fast_load_be32(buf, bit_off);
                    y += (int)(lb >> (32 - linbits));
                    bit_off += (uint32_t)linbits;
                }
                if (y != 0) {
                    uint32_t sb = fast_load_be32(buf, bit_off);
                    bit_off++;
                    if ((int32_t)sb < 0) y = -y;
                }
            }

            is[i] = x;
            is[i + 1] = y;
            i += 2;
        }
#endif
        if (r == 3) break;

        /* Safe tail path (< 32 bits remaining before end_bit) */
        while (i < reg_end && bit_off < end_bit) {
            uint32_t w = load_be32_at(buf, bit_off, end_bit);
            uint32_t prefix = w >> (32 - HUFF_BITS);
            int16_t hit = lut[prefix];
            const MP3HuffEntry *e = NULL;

            if (hit >= 0) {
                const MP3HuffEntry *cand = &entries[hit];
                if (bit_off + cand->hlen <= end_bit) {
                    bit_off += cand->hlen;
                    w <<= cand->hlen;
                    e = cand;
                }
            } else {
                uint16_t s = sub_s[prefix];
                uint16_t en = sub_e[prefix];
                for (uint16_t idx = s; idx < en; idx++) {
                    const MP3HuffEntry *cand = &entries[idx];
                    if (bit_off + cand->hlen <= end_bit) {
                        if ((w >> (32 - cand->hlen)) == cand->code) {
                            bit_off += cand->hlen;
                            w <<= cand->hlen;
                            e = cand;
                            break;
                        }
                    }
                }
            }

            if (!e) {
                r = 3;
                break;
            }

            int x = e->x;
            int y = e->y;

            if (linbits == 0) {
                if (e->hlen <= 23 && bit_off + 2 <= end_bit) {
                    if (x != 0) {
                        if ((int32_t)w < 0) x = -x;
                        w <<= 1;
                        bit_off++;
                    }
                    if (y != 0) {
                        if ((int32_t)w < 0) y = -y;
                        bit_off++;
                    }
                } else {
                    if (x != 0) {
                        uint32_t sb = fast_load_be32(buf, bit_off);
                        bit_off++;
                        if ((int32_t)sb < 0) x = -x;
                    }
                    if (y != 0) {
                        uint32_t sb = fast_load_be32(buf, bit_off);
                        bit_off++;
                        if ((int32_t)sb < 0) y = -y;
                    }
                }
            } else {
                if (x == 15) {
                    uint32_t lb = fast_load_be32(buf, bit_off);
                    x += (int)(lb >> (32 - linbits));
                    bit_off += (uint32_t)linbits;
                }
                if (x != 0) {
                    uint32_t sb = fast_load_be32(buf, bit_off);
                    bit_off++;
                    if ((int32_t)sb < 0) x = -x;
                }
                if (y == 15) {
                    uint32_t lb = fast_load_be32(buf, bit_off);
                    y += (int)(lb >> (32 - linbits));
                    bit_off += (uint32_t)linbits;
                }
                if (y != 0) {
                    uint32_t sb = fast_load_be32(buf, bit_off);
                    bit_off++;
                    if ((int32_t)sb < 0) y = -y;
                }
            }

            is[i] = x;
            is[i + 1] = y;
            i += 2;
        }
    }

    /* 7. Decode count1 quads */
    {
        int c1_idx = 32 + gi->count1table_select;
        const MP3HuffTable *table = mp3_get_huffman_table(c1_idx);
        if (table && table->entries) {
            const MP3HuffEntry *entries = table->entries;
            const int16_t *lut = g_huff_lut[c1_idx];
            const uint16_t *sub_s = g_huff_sub_start[c1_idx];
            const uint16_t *sub_e = g_huff_sub_end[c1_idx];

#ifdef __AMIGA__
            if (end_bit >= 12 && bit_off <= end_bit - 12 && i + 4 <= 576) {
                int32_t *is_out = &is[i];
                bit_off = mp3_huff_c1_fast_asm(
                    buf, bit_off, end_bit - 12,
                    &is[i], &is[572],
                    count1_prefix[c1_idx-32], count1_values, &is_out);
                i = (int)(is_out - is);
            }
#else
            /* Fast count1 path (>= 32 bits remaining) */
            while (i + 4 <= 576 && bit_off + 32 <= end_bit) {
                uint32_t bw = fast_load_be32(buf, bit_off);
                uint32_t prefix = bw >> (32 - HUFF_BITS);
                int16_t hit = lut[prefix];
                const MP3HuffEntry *e = NULL;

                if (hit >= 0) {
                    e = &entries[hit];
                    bit_off += e->hlen;
                    bw <<= e->hlen;
                } else {
                    uint16_t s = sub_s[prefix];
                    uint16_t en = sub_e[prefix];
                    for (uint16_t idx = s; idx < en; idx++) {
                        const MP3HuffEntry *cand = &entries[idx];
                        if ((bw >> (32 - cand->hlen)) == cand->code) {
                            bit_off += cand->hlen;
                            bw <<= cand->hlen;
                            e = cand;
                            break;
                        }
                    }
                    if (!e) break;
                }

                int ex = e->x;
                if (ex & 8) { is[i]     = ((int32_t)bw < 0) ? -1 : 1; bw <<= 1; bit_off++; } else { is[i]     = 0; }
                if (ex & 4) { is[i + 1] = ((int32_t)bw < 0) ? -1 : 1; bw <<= 1; bit_off++; } else { is[i + 1] = 0; }
                if (ex & 2) { is[i + 2] = ((int32_t)bw < 0) ? -1 : 1; bw <<= 1; bit_off++; } else { is[i + 2] = 0; }
                if (ex & 1) { is[i + 3] = ((int32_t)bw < 0) ? -1 : 1;           bit_off++; } else { is[i + 3] = 0; }
                i += 4;
            }
#endif

            /* Tail count1 path (< 32 bits remaining) */
            while (i + 4 <= 576 && bit_off < end_bit) {
                uint32_t bw = load_be32_at(buf, bit_off, end_bit);
                uint32_t prefix = bw >> (32 - HUFF_BITS);
                int16_t hit = lut[prefix];
                const MP3HuffEntry *e = NULL;

                if (hit >= 0) {
                    const MP3HuffEntry *cand = &entries[hit];
                    if (bit_off + cand->hlen <= end_bit) {
                        bit_off += cand->hlen;
                        bw <<= cand->hlen;
                        e = cand;
                    }
                } else {
                    uint16_t s = sub_s[prefix];
                    uint16_t en = sub_e[prefix];
                    for (uint16_t idx = s; idx < en; idx++) {
                        const MP3HuffEntry *cand = &entries[idx];
                        if (bit_off + cand->hlen <= end_bit) {
                            if ((bw >> (32 - cand->hlen)) == cand->code) {
                                bit_off += cand->hlen;
                                bw <<= cand->hlen;
                                e = cand;
                                break;
                            }
                        }
                    }
                }

                if (!e) {
                    break;
                }

                int ex = e->x;
                if (bit_off + 4 <= end_bit) {
                    if (ex & 8) { is[i]     = ((int32_t)bw < 0) ? -1 : 1; bw <<= 1; bit_off++; } else { is[i]     = 0; }
                    if (ex & 4) { is[i + 1] = ((int32_t)bw < 0) ? -1 : 1; bw <<= 1; bit_off++; } else { is[i + 1] = 0; }
                    if (ex & 2) { is[i + 2] = ((int32_t)bw < 0) ? -1 : 1; bw <<= 1; bit_off++; } else { is[i + 2] = 0; }
                    if (ex & 1) { is[i + 3] = ((int32_t)bw < 0) ? -1 : 1;           bit_off++; } else { is[i + 3] = 0; }
                } else {
                    int signs = (ex & 1) + ((ex >> 1) & 1) + ((ex >> 2) & 1) + (ex >> 3);
                    if (bit_off + signs > end_bit) break;
                    for (int q = 0; q < 4; q++) {
                        if (ex & (8 >> q)) {
                            uint32_t sb = fast_load_be32(buf, bit_off);
                            bit_off++;
                            is[i + q] = ((int32_t)sb < 0) ? -1 : 1;
                        } else {
                            is[i + q] = 0;
                        }
                    }
                }
                i += 4;
            }
        }
    }

    if (i < 576 && ((gi->window_switching_flag && gi->block_type == 2) || gi->mixed_block_flag)) {
        memset(&is[i], 0, (size_t)(576 - i) * sizeof(int32_t));
    }

    br->bit_offset = end_bit;
    return i;
}
