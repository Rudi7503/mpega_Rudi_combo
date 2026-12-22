#ifndef MP3_DCT32_INT_H
#define MP3_DCT32_INT_H

#include <stdint.h>

static inline int32_t mul_q27(int32_t x, int32_t c_q27) {
#ifdef __AMIGA__
    int32_t hi, lo = x;
    __asm__ (
        "muls.l %2,%0:%1\n\t"
        "lsl.l #5,%0\n\t"
        "moveq #27,%%d0\n\t"
        "lsr.l %%d0,%1\n\t"
        "or.l %1,%0"
        : "=&d"(hi), "+d"(lo)
        : "d"(c_q27)
        : "d0", "cc"
    );
    return hi;
#else
    return (int32_t)(((int64_t)x * (int64_t)c_q27) >> 27);
#endif
}

static inline int16_t clamp_i16(int32_t x) {
    if (x > 32767) return 32767;
    if (x < -32768) return -32768;
    return (int16_t)x;
}

static inline void dct4_q16(const int32_t in[4], int32_t out[4]) {
    const int32_t c1 = 72638081;   /* 0.5411961001 * 2^27 */
    const int32_t c3 = 175363911;  /* 1.3065629649 * 2^27 */
    const int32_t c2 = 94906266;   /* 0.7071067812 * 2^27 */
    int32_t e0 = in[0] + in[3], e1 = in[1] + in[2];
    int32_t o0 = mul_q27(in[0] - in[3], c1);
    int32_t o1 = mul_q27(in[1] - in[2], c3);
    int32_t E0 = e0 + e1;
    int32_t E1 = mul_q27(e0 - e1, c2);
    int32_t O0 = o0 + o1;
    int32_t O1 = mul_q27(o0 - o1, c2);
    out[0] = E0;
    out[2] = E1;
    out[1] = O0 + O1;
    out[3] = O1;
}

static inline void dct8_q16(const int32_t in[8], int32_t out[8]) {
    static const int32_t c[4] = {
        68423603,   /* 0.5097955791 * 2^27 */
        80711146,   /* 0.6013448869 * 2^27 */
        120792764,  /* 0.8999762231 * 2^27 */
        343988743   /* 2.5629154477 * 2^27 */
    };
    int32_t ev[4], od[4], E[4], O[4];
    for (int i = 0; i < 4; i++) {
        ev[i] = in[i] + in[7 - i];
        od[i] = mul_q27(in[i] - in[7 - i], c[i]);
    }
    dct4_q16(ev, E);
    dct4_q16(od, O);
    out[0] = E[0]; out[2] = E[1]; out[4] = E[2]; out[6] = E[3];
    out[1] = O[0] + O[1]; out[3] = O[1] + O[2]; out[5] = O[2] + O[3]; out[7] = O[3];
}

static inline void dct16_q16(const int32_t in[16], int32_t out[16]) {
    static const int32_t c[8] = {
        67433593,   /* 0.5024192862 * 2^27 */
        70128581,   /* 0.5224986149 * 2^27 */
        76093949,   /* 0.5669440348 * 2^27 */
        86814957,   /* 0.6468217834 * 2^27 */
        105784323,  /* 0.7881546235 * 2^27 */
        142361681,  /* 1.0606776860 * 2^27 */
        231182940,  /* 1.7224470982 * 2^27 */
        684664579   /* 5.1011486187 * 2^27 */
    };
    int32_t ev[8], od[8], E[8], O[8];
    for (int i = 0; i < 8; i++) {
        ev[i] = in[i] + in[15 - i];
        od[i] = mul_q27(in[i] - in[15 - i], c[i]);
    }
    dct8_q16(ev, E);
    dct8_q16(od, O);
    for (int i = 0; i < 8; i++) out[2 * i] = E[i];
    for (int i = 0; i < 7; i++) out[2 * i + 1] = O[i] + O[i + 1];
    out[15] = O[7];
}

static inline void fast_polyphase_matrix_q11_int(const int32_t in[32], int16_t V[64]) {
    static const int32_t c[16] = {
        67189795,   /* 0.5006029982 * 2^27 */
        67843165,   /* 0.5054709599 * 2^27 */
        69182166,   /* 0.5154473099 * 2^27 */
        71275328,   /* 0.5310425911 * 2^27 */
        74236350,   /* 0.5531038960 * 2^27 */
        78240207,   /* 0.5829349682 * 2^27 */
        83551096,   /* 0.6225041230 * 2^27 */
        90571285,   /* 0.6748083415 * 2^27 */
        99930001,   /* 0.7445362710 * 2^27 */
        112655600,  /* 0.8393496454 * 2^27 */
        130535900,  /* 0.9725682379 * 2^27 */
        156959573,  /* 1.1694399334 * 2^27 */
        199201213,  /* 1.4841646163 * 2^27 */
        276190531,  /* 2.0577810100 * 2^27 */
        457361630,  /* 3.4076084185 * 2^27 */
        1367679725  /* 10.1900081235 * 2^27 */
    };
    int32_t ev[16], od[16], E[16], O[16], Y[32];
    for (int i = 0; i < 16; i++) {
        ev[i] = in[i] + in[31 - i];
        od[i] = mul_q27(in[i] - in[31 - i], c[i]);
    }
    dct16_q16(ev, E);
    dct16_q16(od, O);
    for (int i = 0; i < 16; i++) Y[2 * i] = E[i];
    for (int i = 0; i < 15; i++) Y[2 * i + 1] = O[i] + O[i + 1];
    Y[31] = O[15];

    V[16] = 0;
    for (int i = 0; i < 16; i++) {
        int16_t q11 = clamp_i16(Y[16 + i] >> 5);
        V[i] = q11;
        V[32 - i] = (int16_t)(-q11);
    }
    V[48] = clamp_i16(-(Y[0] >> 5));
    for (int k = 1; k < 16; k++) {
        int16_t q11 = clamp_i16(-(Y[k] >> 5));
        V[48 - k] = q11;
        V[48 + k] = q11;
    }
}

static inline void fast_polyphase_matrix_q11(const float in_f[32], int16_t V[64]) {
    int32_t in[32];
    for (int i = 0; i < 32; i++) {
        in[i] = (int32_t)(in_f[i] * 65536.0f);
    }
    fast_polyphase_matrix_q11_int(in, V);
}

#endif /* MP3_DCT32_INT_H */
