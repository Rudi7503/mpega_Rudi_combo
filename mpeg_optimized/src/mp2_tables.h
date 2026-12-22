#ifndef MP2_TABLES_H
#define MP2_TABLES_H

#include <stdint.h>

/*
 * ISO/IEC 11172-3 (MPEG-1 Layer II) & ISO/IEC 13818-3 (MPEG-2 LSF Layer II) tables
 */

/* Quantization step counts (index 1..17; 0 = unused) */
static const uint16_t mp2_nlevels[18] = {
    0, 3, 5, 7, 9, 15, 31, 63, 127, 255, 511, 1023, 2047, 4095, 8191, 16383, 32767, 65535
};

/* Bits to read: grouped (5,7,10 for 3 samples) or ungrouped (3..16 per sample) */
static const uint8_t mp2_bits[18] = {
    0, 5, 7, 3, 10, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16
};

/* 1 if 3 samples are grouped into one codeword, 0 otherwise */
static const uint8_t mp2_grouped[18] = {
    0, 1, 1, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
};

/* round((1 << 30) / nlevels[q]) */
static const uint32_t mp2_inv_n_q30[18] = {
    0U,
    357913941U, /* 3 */
    214748365U, /* 5 */
    153391689U, /* 7 */
    119304647U, /* 9 */
    71582788U,  /* 15 */
    34636834U,  /* 31 */
    17043521U,  /* 63 */
    8454660U,   /* 127 */
    4210752U,   /* 255 */
    2099964U,   /* 511 */
    1049470U,   /* 1023 */
    524672U,    /* 2047 */
    262320U,    /* 4095 */
    131156U,    /* 8191 */
    65577U,     /* 16383 */
    32788U,     /* 32767 */
    16394U      /* 65535 */
};

/* Scalefactor table: round(2.0 * 2^(-i/3) * 65536) for i = 0..62, 0 for 63 */
static const int32_t mp2_sf_q16[64] = {
    131072, 104032, 82570, 65536, 52016, 41285, 32768, 26008,
     20643,  16384, 13004, 10321,  8192,  6502,  5161,  4096,
      3251,   2580,  2048,  1625,  1290,  1024,   813,   645,
       512,    406,   323,   256,   203,   161,   128,   102,
        81,     64,    51,    40,    32,    25,    20,    16,
        13,     10,     8,     6,     5,     4,     3,     3,
         2,      2,     1,     1,     1,     1,     0,     0,
         0,      0,     0,     0,     0,     0,     0,     0
};

/*
 * Quantization index lists (maps [alloc_idx] -> quant_idx 1..17).
 * Standard ISO 11172-3 B.2a..d and ISO 13818-3 B.1 use 7 distinct row patterns.
 */
static const uint8_t mp2_qrow_4a[15] = { 1, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17 }; /* nbal=4, row A (sb 0..2 in B.2a/b) */
static const uint8_t mp2_qrow_4b[15] = { 1, 2, 3, 4, 5, 6, 7,  8,  9, 10, 11, 12, 13, 14, 17 }; /* nbal=4, row B (sb 3..10 in B.2a/b) */
static const uint8_t mp2_qrow_3a[7]  = { 1, 2, 3, 4, 5, 6, 17 };                               /* nbal=3 (sb 11..22 in B.2a/b) */
static const uint8_t mp2_qrow_2a[3]  = { 1, 2, 17 };                                           /* nbal=2 (sb 23..29 in B.2a/b) */
static const uint8_t mp2_qrow_4c[15] = { 1, 2, 4, 5, 6, 7, 8,  9, 10, 11, 12, 13, 14, 15, 16 }; /* nbal=4, MPEG-1 low bitrate */
static const uint8_t mp2_qrow_lsf[15] = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15 };
static const uint8_t mp2_qrow_3b[7]  = { 1, 2, 4, 5, 6, 7,  8 };                               /* nbal=3, LSF sb 4..10 */
static const uint8_t mp2_qrow_2b[3]  = { 1, 2, 4 };                                            /* nbal=2, LSF sb 11..29 */

typedef struct {
    uint8_t nbal;
    const uint8_t *qlist;
} MP2SubbandAlloc;

typedef struct {
    int sblimit;
    MP2SubbandAlloc sb[30];
} MP2AllocTable;

static const MP2AllocTable mp2_alloc_tables[5] = {
    /* 0: ISO 11172-3 B.2a (sblimit=27) */
    { 27, {
        {4, mp2_qrow_4a}, {4, mp2_qrow_4a}, {4, mp2_qrow_4a},
        {4, mp2_qrow_4b}, {4, mp2_qrow_4b}, {4, mp2_qrow_4b}, {4, mp2_qrow_4b},
        {4, mp2_qrow_4b}, {4, mp2_qrow_4b}, {4, mp2_qrow_4b}, {4, mp2_qrow_4b},
        {3, mp2_qrow_3a}, {3, mp2_qrow_3a}, {3, mp2_qrow_3a}, {3, mp2_qrow_3a},
        {3, mp2_qrow_3a}, {3, mp2_qrow_3a}, {3, mp2_qrow_3a}, {3, mp2_qrow_3a},
        {3, mp2_qrow_3a}, {3, mp2_qrow_3a}, {3, mp2_qrow_3a}, {3, mp2_qrow_3a},
        {2, mp2_qrow_2a}, {2, mp2_qrow_2a}, {2, mp2_qrow_2a}, {2, mp2_qrow_2a}
    }},
    /* 1: ISO 11172-3 B.2b (sblimit=30) */
    { 30, {
        {4, mp2_qrow_4a}, {4, mp2_qrow_4a}, {4, mp2_qrow_4a},
        {4, mp2_qrow_4b}, {4, mp2_qrow_4b}, {4, mp2_qrow_4b}, {4, mp2_qrow_4b},
        {4, mp2_qrow_4b}, {4, mp2_qrow_4b}, {4, mp2_qrow_4b}, {4, mp2_qrow_4b},
        {3, mp2_qrow_3a}, {3, mp2_qrow_3a}, {3, mp2_qrow_3a}, {3, mp2_qrow_3a},
        {3, mp2_qrow_3a}, {3, mp2_qrow_3a}, {3, mp2_qrow_3a}, {3, mp2_qrow_3a},
        {3, mp2_qrow_3a}, {3, mp2_qrow_3a}, {3, mp2_qrow_3a}, {3, mp2_qrow_3a},
        {2, mp2_qrow_2a}, {2, mp2_qrow_2a}, {2, mp2_qrow_2a}, {2, mp2_qrow_2a},
        {2, mp2_qrow_2a}, {2, mp2_qrow_2a}, {2, mp2_qrow_2a}
    }},
    /* 2: ISO 11172-3 B.2c (sblimit=8) */
    { 8, {
        {4, mp2_qrow_4c}, {4, mp2_qrow_4c},
        {3, mp2_qrow_3b}, {3, mp2_qrow_3b}, {3, mp2_qrow_3b}, {3, mp2_qrow_3b},
        {3, mp2_qrow_3b}, {3, mp2_qrow_3b}
    }},
    /* 3: ISO 11172-3 B.2d (sblimit=12) */
    { 12, {
        {4, mp2_qrow_4c}, {4, mp2_qrow_4c},
        {3, mp2_qrow_3b}, {3, mp2_qrow_3b}, {3, mp2_qrow_3b}, {3, mp2_qrow_3b},
        {3, mp2_qrow_3b}, {3, mp2_qrow_3b}, {3, mp2_qrow_3b}, {3, mp2_qrow_3b},
        {3, mp2_qrow_3b}, {3, mp2_qrow_3b}
    }},
    /* 4: ISO 13818-3 B.1 LSF (sblimit=30) */
    { 30, {
        {4, mp2_qrow_lsf}, {4, mp2_qrow_lsf}, {4, mp2_qrow_lsf}, {4, mp2_qrow_lsf},
        {3, mp2_qrow_3b}, {3, mp2_qrow_3b}, {3, mp2_qrow_3b}, {3, mp2_qrow_3b},
        {3, mp2_qrow_3b}, {3, mp2_qrow_3b}, {3, mp2_qrow_3b},
        {2, mp2_qrow_2b}, {2, mp2_qrow_2b}, {2, mp2_qrow_2b}, {2, mp2_qrow_2b},
        {2, mp2_qrow_2b}, {2, mp2_qrow_2b}, {2, mp2_qrow_2b}, {2, mp2_qrow_2b},
        {2, mp2_qrow_2b}, {2, mp2_qrow_2b}, {2, mp2_qrow_2b}, {2, mp2_qrow_2b},
        {2, mp2_qrow_2b}, {2, mp2_qrow_2b}, {2, mp2_qrow_2b}, {2, mp2_qrow_2b},
        {2, mp2_qrow_2b}, {2, mp2_qrow_2b}, {2, mp2_qrow_2b}
    }}
};

#endif /* MP2_TABLES_H */
