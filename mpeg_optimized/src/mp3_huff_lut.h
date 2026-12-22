#ifndef MP3_HUFF_LUT_H
#define MP3_HUFF_LUT_H

#include <stdint.h>

/* Big pairs: 0xffff = subtable. A nonzero low nibble otherwise
   contains the total length, with signed x (byte) and y (nibble).
   Zero low nibble retains the unsigned hlen/x/y format for escapes. */
enum { HUFF_BITS = 9, HUFF_SIZE = 1 << HUFF_BITS };
static int16_t g_huff_lut[34][HUFF_SIZE];
static int16_t g_huff_packed_lut[34][HUFF_SIZE];
static uint16_t g_huff_sub_start[34][HUFF_SIZE], g_huff_sub_end[34][HUFF_SIZE];
/* Each count1 prefix maps to a byte offset (multiple of 16) and
   the number of bits consumed, including signs. Four trits give 81 quads. */
static uint16_t count1_prefix[2][1024];
static int32_t count1_values[81][4];

static void init_count1(int t, const MP3HuffEntry *e)
{
    int suffix = 10 - e->hlen;
    for (int c = 0; c < (1 << suffix); ++c) {
        int left = suffix, index = 0;
        int32_t quad[4];
        for (int j = 0; j < 4; ++j) {
            int value = 0;
            if (e->x & (8 >> j))
                value = (c & (1 << --left)) ? -1 : 1;
            index = 3*index + value + 1;
            quad[j] = value;
        }
        for (int j = 0; j < 4; ++j) count1_values[index][j] = quad[j];
        count1_prefix[t-32][(e->code << suffix) | c] = 16*index + (10-left);
    }
}

static int g_huff_lut_ready = 0;

static void init_huff_fast_lut(void)
{
    if (g_huff_lut_ready) return;
    for (int t = 0; t < 34; t++) {
        const MP3HuffTable *tbl = mp3_get_huffman_table(t);
        for (int i = 0; i < HUFF_SIZE; i++) {
            g_huff_lut[t][i] = -1;
            g_huff_packed_lut[t][i] = -1;
            g_huff_sub_start[t][i] = 0xFFFF;
            g_huff_sub_end[t][i] = 0;
        }
        if (!tbl || !tbl->entries) continue;
        for (int idx = 0; idx < (int)tbl->num_entries; idx++) {
            int hlen = tbl->entries[idx].hlen;
            uint32_t code = tbl->entries[idx].code;
            if (hlen == 0) continue;
            if (t >= 32) init_count1(t, &tbl->entries[idx]);
            if (hlen <= HUFF_BITS) {
                int sh = HUFF_BITS - hlen;
                int base = (int)(code << sh);
                int cnt = 1 << sh;
                int16_t packed = (int16_t)((hlen << 12) | ((tbl->entries[idx].x & 15) << 8) | ((tbl->entries[idx].y & 15) << 4));
                for (int c = 0; c < cnt; c++) {
                    g_huff_lut[t][base + c] = (int16_t)idx;
                    int x = tbl->entries[idx].x, y = tbl->entries[idx].y;
                    int signs = (x != 0) + (y != 0);
                    if (t < 32 && y <= 7 && !(tbl->linbits && x == 15) && sh >= signs) {
                        int left = sh;
                        if (x && (c & (1 << --left))) x = -x;
                        if (y && (c & (1 << --left))) y = -y;
                        g_huff_packed_lut[t][base+c] =
                            (int16_t)(((x & 255) << 8) | ((y & 15) << 4) | (hlen+signs));
                    } else {
                        g_huff_packed_lut[t][base+c] = packed;
                    }
                }
            } else {
                int p = (int)(code >> (hlen - HUFF_BITS));
                if ((uint16_t)idx < g_huff_sub_start[t][p]) {
                    g_huff_sub_start[t][p] = (uint16_t)idx;
                }
                if ((uint16_t)(idx + 1) > g_huff_sub_end[t][p]) {
                    g_huff_sub_end[t][p] = (uint16_t)(idx + 1);
                }
            }
        }
    }
    g_huff_lut_ready = 1;
}

static inline uint32_t load_be32_at(const uint8_t *buf, uint32_t bit_off, uint32_t end_bit)
{
    uint32_t byte_off = bit_off >> 3;
    uint32_t end_byte = (end_bit + 7) >> 3;
    uint32_t val = 0;

    if (byte_off + 4 <= end_byte) {
        val = ((uint32_t)buf[byte_off] << 24) |
              ((uint32_t)buf[byte_off + 1] << 16) |
              ((uint32_t)buf[byte_off + 2] << 8) |
              (uint32_t)buf[byte_off + 3];
    } else {
        for (int i = 0; i < 4; i++) {
            val <<= 8;
            if (byte_off + i < end_byte) {
                val |= buf[byte_off + i];
            }
        }
    }

    return val << (bit_off & 7);
}

#endif /* MP3_HUFF_LUT_H */