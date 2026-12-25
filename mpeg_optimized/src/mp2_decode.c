#include "mp3_def.h"
#include "mp2_tables.h"
#include <string.h>

#ifdef __AMIGA__
extern void mp3_zero_ammx(void *dst, int count_32b_blocks);
static inline uint32_t mulu64_shr16(uint32_t a, uint32_t b) {
    uint32_t hi, lo = b;
    __asm__("mulu.l %2,%0:%1" : "=d"(hi), "+d"(lo) : "d"(a));
    return (hi << 16) | (lo >> 16);
}
#else
static inline uint32_t mulu64_shr16(uint32_t a, uint32_t b) {
    return (uint32_t)(((uint64_t)a * (uint64_t)b) >> 16);
}
#endif

/* Initialize once at library load, before exposing the decoder to clients.
   Include unused codewords so every bit pattern has the original mapping. */
static int8_t triplets[32 + 128 + 1024][4];
/* q=3 uses three independent 3-bit codes, MSB first. Preserve 7 as +4
   even for the reserved pattern. A fourth byte keeps the same index scale
   as the grouped codebooks. No extra branch in the 12-triplet loop. */
static int8_t independent3[512][4];
static const int8_t (*group_table[18])[4];

void mp2_init_triplets(void)
{
    for (int code = 0; code < 512; ++code) {
        independent3[code][0] = (code >> 6) - 3;
        independent3[code][1] = ((code >> 3) & 7) - 3;
        independent3[code][2] = (code & 7) - 3;
    }
    group_table[3] = independent3;
    int offset = 0;
    for (int q = 1; q < 18; ++q) {
        if (!mp2_grouped[q]) continue;
        int levels = mp2_nlevels[q];
        int size = 1 << mp2_bits[q];
        group_table[q] = triplets + offset;
        for (int code = 0; code < size; ++code) {
            int value = code;
            int8_t *dst = triplets[offset++];
            dst[0] = (value % levels) - (levels >> 1);
            value /= levels;
            dst[1] = (value % levels) - (levels >> 1);
            dst[2] = (value / levels) - (levels >> 1);
        }
    }
}

typedef struct {
    const uint8_t *ptr;
    const uint8_t *end;
    uint32_t buf;
    int bits;
} MP2BitReader;

static inline void mp2_br_init(MP2BitReader *br, const uint8_t *data, int len) {
    br->ptr  = data;
    br->end  = data + len;
    br->buf  = 0;
    br->bits = 0;
}

static inline uint32_t mp2_br_read(MP2BitReader *br, int n) {
    /* Reads are at most 16 bits. One refill leaves at most 31 bits.
       Preserve zero extension at the boundary, including truncated frames. */
    if (br->bits < n) {
        uint32_t word = 0;
        if (br->end - br->ptr >= 2) {
#ifdef __AMIGA__
            word = *(const uint16_t *)br->ptr;
#else
            word = ((uint32_t)br->ptr[0] << 8) | br->ptr[1];
#endif
            br->ptr += 2;
        } else if (br->ptr < br->end) {
            word = (uint32_t)*br->ptr++ << 8;
        }
        br->buf = (br->buf << 16) | word;
        br->bits += 16;
    }
    br->bits -= n;
    uint32_t val = (br->buf >> br->bits) & ((1U << n) - 1U);
    return val;
}

static int mp2_select_table(const MP3Header *hdr) {
    if (hdr->version != 1) {
        return 4; /* MPEG-2 LSF */
    }
    int bpch = (hdr->channels == 1) ? hdr->bitrate_kbps : (hdr->bitrate_kbps >> 1);
    if (bpch <= 48) {
        return (hdr->sample_rate == 32000) ? 3 : 2;
    }
    if (bpch <= 80) {
        return 0;
    }
    return (hdr->sample_rate == 48000) ? 0 : 1;
}

/* All level counts are odd. The old numerator was exactly twice
   (code - levels/2). Halving before multiplication fits signed 32 bits
   even for unused codes (see tests/quant.c). Keep the original Q16. */
static inline int32_t mp2_dequant(int centered, uint32_t scale_q30) {
    return (centered * (int32_t)scale_q30) >> 13;
}

int mp2_decode_frame(const uint8_t *frame_buf, const MP3Header *hdr,
                     MP3SynthState *synth, int16_t *pcm_l, int16_t *pcm_r, int force_mono) {
    int offset = 4 + (hdr->error_protection == 0 ? 2 : 0);
    if (offset >= hdr->frame_size) return -1;

    const uint8_t *bptr = frame_buf + offset;
    const uint8_t *const bend = frame_buf + hdr->frame_size;
    uint32_t bbuf = 0;
    int bbits = 0;

#define MP2_READ(n_bits, out_var) do { \
    int _n = (n_bits); \
    if (bbits < _n) { \
        uint32_t _w = 0; \
        if (bptr + 2 <= bend) { \
            _w = *(const uint16_t *)bptr; \
            bptr += 2; \
        } else if (bptr < bend) { \
            _w = (uint32_t)*bptr++ << 8; \
        } \
        bbuf = (bbuf << 16) | _w; \
        bbits += 16; \
    } \
    bbits -= _n; \
    (out_var) = (bbuf >> bbits) & ((1U << _n) - 1U); \
} while (0)

    int t_idx = mp2_select_table(hdr);
    const MP2AllocTable *tbl = &mp2_alloc_tables[t_idx];
    int sblimit = tbl->sblimit;
    int ch_num = hdr->channels;
    int bound = (hdr->channel_mode == 1) ? ((hdr->mode_extension + 1) * 4) : sblimit;
    if (bound > sblimit) bound = sblimit;

    uint8_t bit_alloc[2][32];
    uint8_t scfsi[2][32];
    /* The bitstream repeats the same active subbands for all 12 triplets. */
    MP2Band *bands = synth->bands;
    int count = 0;

    /* 1. Bit allocation */
    for (int sb = 0; sb < bound; sb++) {
        int nbal = tbl->sb[sb].nbal;
        for (int ch = 0; ch < ch_num; ch++) {
            uint32_t _ba;
            MP2_READ(nbal, _ba);
            bit_alloc[ch][sb] = (uint8_t)_ba;
        }
    }
    for (int sb = bound; sb < sblimit; sb++) {
        uint32_t _ba;
        MP2_READ(tbl->sb[sb].nbal, _ba);
        uint8_t ba = (uint8_t)_ba;
        bit_alloc[0][sb] = ba;
        bit_alloc[1][sb] = ba;
    }

    /* 2. Scale factor selection info (SCFSI) */
    for (int sb = 0; sb < sblimit; sb++) {
        for (int ch = 0; ch < ch_num; ch++) {
            if (bit_alloc[ch][sb] != 0) {
                uint32_t _sc;
                MP2_READ(2, _sc);
                scfsi[ch][sb] = (uint8_t)_sc;
            }
        }
    }

    /* 3. Scale factors & precomputed scale_q30 per group */
    for (int sb = 0; sb < sblimit; sb++) {
        for (int ch = 0; ch < ch_num; ch++) {
            uint8_t ba = bit_alloc[ch][sb];
            if (ba != 0) {
                uint32_t s0, s1, s2;
                switch (scfsi[ch][sb]) {
                    case 0:
                        MP2_READ(6, s0);
                        MP2_READ(6, s1);
                        MP2_READ(6, s2);
                        break;
                    case 1:
                        MP2_READ(6, s0);
                        s1 = s0;
                        MP2_READ(6, s2);
                        break;
                    case 2:
                        MP2_READ(6, s0);
                        s1 = s0;
                        s2 = s0;
                        break;
                    default: /* 3 */
                        MP2_READ(6, s0);
                        MP2_READ(6, s1);
                        s2 = s1;
                        break;
                }
                uint8_t q = tbl->sb[sb].qlist[ba - 1];
                int shared = sb >= bound && ch_num == 2;
                if (!shared || ch == 0) {
                    MP2Band *band = &bands[count++];
                    band->sb = sb;
                    band->ch = ch;
                    band->center = mp2_nlevels[q] >> 1;
                    band->bits = q == 3 ? 9 : mp2_bits[q];
                    band->triplets = group_table[q];
                    band->shared = shared;
                }
                /* Slot 0 is always the first output. Only a shared band
                   needs slot 1 for the right channel. */
                uint32_t *scale = bands[count - 1].scale[shared ? ch : 0];
                uint32_t inv_n = mp2_inv_n_q30[q];
                scale[0] = mulu64_shr16(mp2_sf_q16[s0], inv_n);
                scale[1] = mulu64_shr16(mp2_sf_q16[s1], inv_n);
                scale[2] = mulu64_shr16(mp2_sf_q16[s2], inv_n);
            }
        }
    }

    /* 4. Unpack & dequantize 36 subband samples per subband (3 groups * 4 triplets) */
    const int downmix = force_mono && ch_num == 2;
    const int hq = !synth->fast_ammx;
#ifdef __AMIGA__
    if (downmix || hq)
        mp3_zero_ammx(synth->mp2.mix_q16, ch_num * 144);
    else
        mp3_zero_ammx(synth->mp2.q12, ch_num * 72);
#else
    if (downmix || hq)
        memset(synth->mp2.mix_q16, 0, (size_t)ch_num * sizeof(synth->mp2.mix_q16[0]));
    else
        memset(synth->mp2.q12, 0, (size_t)ch_num * sizeof(synth->mp2.q12[0]));
#endif

    for (int gr = 0; gr < 3; gr++) {
        for (int t = 0; t < 4; t++) {
            int base_t = gr * 12 + t * 3;
            int32_t *const q16_base = &synth->mp2.mix_q16[0][base_t][0];
            int16_t *const q12_base = &synth->mp2.q12[0][base_t][0];
            for (const MP2Band *band = bands; band < bands + count; ++band) {
                int sb = band->sb;
                int center = band->center;
                int nbits = band->bits;
                int d0, d1, d2;
                if (band->triplets) {
                    uint32_t code;
                    MP2_READ(nbits, code);
                    const int8_t *codes = band->triplets[code];
                    d0 = codes[0];
                    d1 = codes[1];
                    d2 = codes[2];
                } else {
                    uint32_t u0, u1, u2;
                    MP2_READ(nbits, u0);
                    MP2_READ(nbits, u1);
                    MP2_READ(nbits, u2);
                    d0 = (int)u0 - center;
                    d1 = (int)u1 - center;
                    d2 = (int)u2 - center;
                }
                /* One destination is the common case. Keep Q16 for HQ /
                   downmix and separate scales for joint stereo. */
                if (!band->shared) {
                    uint32_t scale = band->scale[0][gr];
                    if (downmix || hq) {
                        int32_t *dst = q16_base + (band->ch ? 1152 : 0) + sb;
                        dst[0]  = mp2_dequant(d0, scale);
                        dst[32] = mp2_dequant(d1, scale);
                        dst[64] = mp2_dequant(d2, scale);
                    } else {
                        int16_t *dst = q12_base + (band->ch ? 1152 : 0) + sb;
                        dst[0]  = (int16_t)(mp2_dequant(d0, scale) >> 4);
                        dst[32] = (int16_t)(mp2_dequant(d1, scale) >> 4);
                        dst[64] = (int16_t)(mp2_dequant(d2, scale) >> 4);
                    }
                    continue;
                }
                for (int slot = 0; slot <= band->shared; ++slot) {
                    int out = band->ch + slot;
                    uint32_t scale = band->scale[slot][gr];
                    int32_t x = mp2_dequant(d0, scale);
                    int32_t y = mp2_dequant(d1, scale);
                    int32_t z = mp2_dequant(d2, scale);
                    if (downmix || hq) {
                        int32_t *dst = q16_base + (out ? 1152 : 0) + sb;
                        dst[0]  = x;
                        dst[32] = y;
                        dst[64] = z;
                    } else {
                        int16_t *dst = q12_base + (out ? 1152 : 0) + sb;
                        dst[0]  = (int16_t)(x >> 4);
                        dst[32] = (int16_t)(y >> 4);
                        dst[64] = (int16_t)(z >> 4);
                    }
                }
            }
        }
    }
#undef MP2_READ

    /* Preserve Q16 until after averaging. Use a separate block so that
       converting the first channel cannot overwrite the second. */
    if (downmix) {
        if (hq) {
            for (int start = 0; start < 36; start += 18) {
                for (int t = 0; t < 18; ++t) {
                    for (int sb = 0; sb < 32; ++sb) {
                        synth->mp2.mix_q16[0][start + t][sb] =
                            (synth->mp2.mix_q16[0][start + t][sb] +
                             synth->mp2.mix_q16[1][start + t][sb]) >> 1;
                    }
                }
                mp3_synth_filterbank_18_hq_ctx(synth, 0, &synth->mp2.mix_q16[0][start], pcm_l + 32 * start);
            }
        } else {
            int16_t mixed[18][32];
            for (int start = 0; start < 36; start += 18) {
                for (int t = 0; t < 18; ++t) {
                    for (int sb = 0; sb < 32; ++sb) {
                        int32_t left = synth->mp2.mix_q16[0][start + t][sb];
                        int32_t right = synth->mp2.mix_q16[1][start + t][sb];
                        mixed[t][sb] = (int16_t)((left + right) >> 5);
                    }
                }
                mp3_synth_filterbank_18_ctx(synth, 0, mixed, pcm_l + 32 * start);
            }
        }
    } else {
        for (int ch = 0; ch < ch_num; ++ch) {
            int16_t *pcm = ch ? pcm_r : pcm_l;
            if (!pcm) continue;
            if (hq) {
                mp3_synth_filterbank_18_hq_ctx(synth, ch, synth->mp2.mix_q16[ch], pcm);
                mp3_synth_filterbank_18_hq_ctx(synth, ch, &synth->mp2.mix_q16[ch][18], pcm + 576);
            } else {
                mp3_synth_filterbank_18_ctx(synth, ch, synth->mp2.q12[ch], pcm);
                mp3_synth_filterbank_18_ctx(synth, ch, &synth->mp2.q12[ch][18], pcm + 576);
            }
        }
    }
    return 1152;
}
