#include "mp3_def.h"
#include "mp3_huffman_tables.h"
#include <string.h>
#ifdef __AMIGA__
extern void mp3_zero_ammx(void *dst, int count_32b_blocks);
#endif
#ifdef MPEGA_LIBRARY_BUILD
static float lib_pow43_f(int abs_v)
{
    if (abs_v <= 0) return 0.0f;
    union { float f; uint32_t u; } v;
    v.f = (float)abs_v;
    float x = v.f;
    v.u = 0x2a517d3cu + (v.u / 3u);
    float y = v.f;
    for (int i = 0; i < 4; i++) {
        y = (2.0f * y + x / (y * y)) * (1.0f / 3.0f);
    }
    return x * y;
}
#define MP3_POWF43(v) lib_pow43_f(v)
#else
#include <math.h>
#define MP3_POWF43(v) powf((float)(v), 4.0f / 3.0f)
#endif

static const int sfBandIndex_l[3][23] = {
    {0,4,8,12,16,20,24,30,36,44,52,62,74,90,110,134,162,196,238,288,342,418,576},
    {0,4,8,12,16,20,24,30,36,42,50,60,72,88,106,128,156,190,230,276,330,384,576},
    {0,4,8,12,16,20,24,30,36,44,54,66,82,102,126,156,194,240,296,364,448,550,576}
};

static const int sfBandIndex_s[3][14] = {
    {0,4,8,12,16,22,30,40,52,66,84,106,136,192}, /* 44.1 kHz */
    {0,4,8,12,16,22,28,38,50,64,80,100,126,192}, /* 48 kHz */
    {0,4,8,12,16,22,30,42,58,78,104,138,180,192} /* 32 kHz */
};

static const int pretab[21] = {0,0,0,0,0,0,0,0,0,0,0,1,1,1,1,2,2,3,3,3,2};

/* Normalize each alias-reduction pair by sqrt(1 + Ci*Ci), also in Q31. */
static const float ca[8] = {
    -0.5144957554f, -0.4717319686f, -0.3133774542f, -0.1819131996f,
    -0.0945741925f, -0.0409655829f, -0.0141985686f, -0.0036999747f
};

static const float cs[8] = {
    0.8574929257f, 0.8817419973f, 0.9496286491f, 0.9833145925f,
    0.9955178161f, 0.9991605582f, 0.9998991952f, 0.9999931551f
};

/* Exact 2^(qexp / 4.0) via 4-entry table + IEEE-754 exponent bias add */
static inline float fast_pow2_quarter(int qexp)
{
    static const uint32_t rem_bits[4] = {
        0x3F800000U, /* 2^0.00 = 1.0 */
        0x3F9837F0U, /* 2^0.25 = 1.18920712 */
        0x3FB504F3U, /* 2^0.50 = 1.41421356 */
        0x3FD744FDU  /* 2^0.75 = 1.68179283 */
    };
    int e = qexp >> 2;
    int exp_field = 127 + e;
    if (exp_field <= 0) return 0.0f;
    if (exp_field >= 255) exp_field = 254;
    uint32_t bits = rem_bits[qexp & 3] + ((uint32_t)e << 23);
    union { uint32_t u; float f; } u = { bits };
    return u.f;
}

static inline float dequant_val(int32_t v, float scale)
{
    int abs_v = v < 0 ? -v : v;
    float abs_v_f = (abs_v < 256) ? mp3_pow43_tab[abs_v] : MP3_POWF43(abs_v);
    if (v < 0) abs_v_f = -abs_v_f;
    return abs_v_f * scale;
}

void dequantize_samples(const int32_t is[576], float xr[576], const GranuleInfo *gi)
{
    int sr_idx = gi->sample_rate_idx;
    if (sr_idx < 0 || sr_idx > 2) sr_idx = 0;

    memset(xr, 0, 576 * sizeof(float));

    int is_short = (gi->window_switching_flag && gi->block_type == 2);
    int sf_shift = gi->scalefac_scale ? 2 : 1;
    int base_q = gi->global_gain - 210;

    if (!is_short) {
        int sfb;
        const int *sf_table = sfBandIndex_l[sr_idx];

        for (sfb = 0; sfb <= 21; sfb++) {
            int start = sf_table[sfb];
            int end = sf_table[sfb + 1];
            if (end > 576) end = 576;
            int sf_val = (sfb < 21) ? (gi->scalefac_l[sfb] + (gi->preflag ? pretab[sfb] : 0)) : 0;
            float scale = fast_pow2_quarter(base_q - (sf_val << sf_shift));

            for (int i = start; i < end; i++) {
                int32_t v = is[i];
                if (v != 0) {
                    xr[i] = dequant_val(v, scale);
                }
            }
        }

        if (gi->mixed_block_flag) {
            const int *sf_s_table = sfBandIndex_s[sr_idx];
            int i = 36;
            for (int sfb = 3; sfb < 13; sfb++) {
                int start = sf_s_table[sfb];
                int width = sf_s_table[sfb + 1] - start;
                for (int w = 0; w < 3; w++) {
                    int q = base_q - 8 * gi->subblock_gain[w] - (gi->scalefac_s[sfb][w] << sf_shift);
                    float scale = fast_pow2_quarter(q);
                    for (int j = 0; j < width; j++) {
                        if (i < 576) {
                            int32_t v = is[i++];
                            int freq_idx = start + j;
                            int sb = freq_idx / 6;
                            int k = freq_idx % 6;
                            int dest_idx = sb * 18 + k * 3 + w;
                            if (dest_idx < 576) {
                                xr[dest_idx] = (v != 0) ? dequant_val(v, scale) : 0.0f;
                            }
                        }
                    }
                }
            }
        }
    } else {
        const int *sf_s_table = sfBandIndex_s[sr_idx];
        int i = 0;
        for (int sfb = 0; sfb < 13; sfb++) {
            int start = sf_s_table[sfb];
            int width = sf_s_table[sfb + 1] - start;
            for (int w = 0; w < 3; w++) {
                int q = base_q - 8 * gi->subblock_gain[w] - (gi->scalefac_s[sfb][w] << sf_shift);
                float scale = fast_pow2_quarter(q);
                for (int j = 0; j < width; j++) {
                    if (i < 576) {
                        int32_t v = is[i++];
                        if (v != 0) {
                            int freq_idx = start + j;
                            int sb = freq_idx / 6;
                            int k = freq_idx % 6;
                            int target_idx = sb * 18 + k * 3 + w;
                            if (target_idx < 576) {
                                xr[target_idx] = dequant_val(v, scale);
                            }
                        }
                    }
                }
            }
        }
    }

    if (!(gi->window_switching_flag && gi->block_type == 2 && !gi->mixed_block_flag)) {
        int sb_end = gi->mixed_block_flag ? 1 : 31;
        for (int sb = 0; sb < sb_end; sb++) {
            float *p1 = &xr[sb * 18 + 17];
            float *p2 = &xr[sb * 18 + 18];
            for (int i = 0; i < 8; i++) {
                float pilota = p1[-i];
                float pilotb = p2[i];
                p1[-i] = pilota * cs[i] - pilotb * ca[i];
                p2[i]  = pilotb * cs[i] + pilota * ca[i];
            }
        }
    }
}

static inline int32_t dequant_val_q18(int32_t v, float scale_q18)
{
    int abs_v = v < 0 ? -v : v;
    float abs_v_f = (abs_v < 256) ? mp3_pow43_tab[abs_v] : MP3_POWF43(abs_v);
    int32_t q = (int32_t)(abs_v_f * scale_q18);
    return (v < 0) ? -q : q;
}

#ifdef __AMIGA__
extern const uint32_t mp3_pow43_q12[8192];
extern void mp3_dequant_band_q18_asm(const int32_t *is_ptr, int32_t *xr_ptr, int count, int qexp, const uint32_t *pow43);
extern void mp3_dequant_long_all_asm(const int32_t *is_base, int32_t *xr_base, const int *sf_table,
                                     const int *scalefac_l, const int *pretab, int base_q,
                                     int sf_shift, int preflag, int nz_end, const uint32_t *pow43);
extern void mp3_zero_lwords_asm(int32_t *dst, int count);
extern void mp3_antialias_mac(int32_t *xr_q18, int sb_end, const int32_t cs_q31[8], const int32_t ca_q31[8]);
#else
extern const uint32_t mp3_pow43_q12[8192];
static inline int32_t mul_q31_aa(int32_t x, int32_t c_q31)
{
    return (int32_t)(((int64_t)x * (int64_t)c_q31) >> 31);
}
#endif

static inline int32_t dequant_val_q18_int(int32_t v, int qexp)
{
    static const uint32_t pow2_rem_q14[4] = { 16384U, 19484U, 23170U, 27554U };
    int e = qexp >> 2;
    int rshift = 26 - e;
    if (rshift >= 32) return 0;
    uint32_t p2 = pow2_rem_q14[qexp & 3];
    int abs_v = (v < 0) ? -v : v;
    if (abs_v > 8191) abs_v = 8191;
    uint64_t prod = (uint64_t)mp3_pow43_q12[abs_v] * (uint64_t)p2;
    int32_t q = (rshift > 0) ? (int32_t)(prod >> rshift) : (int32_t)(prod << (-rshift));
    return (v < 0) ? -q : q;
}

int dequantize_samples_q18(const int32_t is[576], int32_t xr_q18[576], const GranuleInfo *gi, int nz_end)
{
    static const int32_t ca_q31[8] = {
        -1104871222, -1013036689, -672972959, -390655622,
        -203096532, -87972919, -30491194, -7945635
    };
    static const int32_t cs_q31[8] = {
        1841452036, 1893526521, 2039311996, 2111652008,
        2137858231, 2145680960, 2147267171, 2147468949
    };

    int sr_idx = gi->sample_rate_idx;
    if (sr_idx < 0 || sr_idx > 2) sr_idx = 0;

    int is_short = (gi->window_switching_flag && gi->block_type == 2);
    int sf_shift = gi->scalefac_scale ? 2 : 1;
    int base_q = gi->global_gain - 210 + 72; /* +18 in exponent => Q18 */

    if (!is_short) {
        const int *sf_table = sfBandIndex_l[sr_idx];

#ifdef __AMIGA__
        mp3_dequant_long_all_asm(is, xr_q18, sf_table, gi->scalefac_l, pretab,
                                 base_q, sf_shift, gi->preflag, nz_end, mp3_pow43_q12);
#else
        int sfb;
        for (sfb = 0; sfb <= 21; sfb++) {
            int start = sf_table[sfb];
            if (start >= nz_end) break;
            int end = sf_table[sfb + 1];
            if (end > nz_end) end = nz_end;
            int sf_val = (sfb < 21) ? (gi->scalefac_l[sfb] + (gi->preflag ? pretab[sfb] : 0)) : 0;
            int qexp = base_q - (sf_val << sf_shift);
            for (int i = start; i < end; i++) {
                int32_t v = is[i];
                xr_q18[i] = (v != 0) ? dequant_val_q18_int(v, qexp) : 0;
            }
        }
        if (nz_end < 576) {
            memset(&xr_q18[nz_end], 0, (size_t)(576 - nz_end) * sizeof(int32_t));
        }
#endif

        if (gi->mixed_block_flag) {
            const int *sf_s_table = sfBandIndex_s[sr_idx];
            int i = 36;
            for (int sfb = 3; sfb < 13; sfb++) {
                int start = sf_s_table[sfb];
                int width = sf_s_table[sfb + 1] - start;
                for (int w = 0; w < 3; w++) {
                    int q = base_q - 8 * gi->subblock_gain[w] - (gi->scalefac_s[sfb][w] << sf_shift);
                    int dest_base = (start / 6) * 18 + (start % 6) * 3 + w;
                    for (int j = 0; j < width; j++) {
                        if (i < 576) {
                            int32_t v = is[i++];
                            if (dest_base < 576) {
                                xr_q18[dest_base] = (v != 0) ? dequant_val_q18_int(v, q) : 0;
                            }
                            dest_base += 3;
                        }
                    }
                }
            }
        }
    } else {
        const int *sf_s_table = sfBandIndex_s[sr_idx];
#ifdef __AMIGA__
        mp3_zero_ammx(xr_q18, 72); /* 72 * 32B = 2304B (576 longs) */
#else
        memset(xr_q18, 0, 576 * sizeof(int32_t));
#endif
        /* Huffman liefert nur [0,nz_end). Das Ziel ist bereits genullt.
           Die Grenze gilt vor dem Umsortieren, nicht fuer den Zielindex. */
        int i = 0, reordered_end = 0;
        for (int sfb = 0; sfb < 13 && i < nz_end; ++sfb) {
            int start = sf_s_table[sfb];
            int width = sf_s_table[sfb + 1] - start;
            for (int w = 0; w < 3 && i < nz_end; ++w) {
                int q = base_q - 8 * gi->subblock_gain[w] - (gi->scalefac_s[sfb][w] << sf_shift);
                int dst = 3 * start + w;
                int end = i + width;
                if (end > nz_end) end = nz_end;
                /* Pro Fenster jede dritte Linie, maximal 3 * 191 + 2. */
                for (; i < end; ++i, dst += 3) {
                    int32_t v = is[i];
                    if (v) xr_q18[dst] = dequant_val_q18_int(v, q);
                }
            }
            /* Das letzte gelesene Band kann nach dem Umsortieren bis
               zu seinem Ende reichen, auch wenn nur Fenster 0 belegt ist. */
            reordered_end = 3 * sf_s_table[sfb + 1];
        }
        nz_end = reordered_end;
    }

    if (!(gi->window_switching_flag && gi->block_type == 2 && !gi->mixed_block_flag)) {
        int sb_end = gi->mixed_block_flag ? 1 : (nz_end + 17) / 18;
        if (sb_end > 31) sb_end = 31;
#ifdef __AMIGA__
        mp3_antialias_mac(xr_q18, sb_end, cs_q31, ca_q31);
#else
        for (int sb = 0; sb < sb_end; sb++) {
            int32_t *p1 = &xr_q18[sb * 18 + 17];
            int32_t *p2 = &xr_q18[sb * 18 + 18];
            for (int i = 0; i < 8; i++) {
                int32_t pilota = p1[-i];
                int32_t pilotb = p2[i];
                if ((pilota | pilotb) == 0) continue;
                int32_t t0 = (int32_t)(((int64_t)pilota * cs_q31[i]) >> 31);
                int32_t t1 = (int32_t)(((int64_t)pilotb * ca_q31[i]) >> 31);
                int32_t t2 = (int32_t)(((int64_t)pilotb * cs_q31[i]) >> 31);
                int32_t t3 = (int32_t)(((int64_t)pilota * ca_q31[i]) >> 31);
                p1[-i] = t0 - t1;
                p2[i]  = t2 + t3;
            }
        }
#endif
    }
    return nz_end;
}
