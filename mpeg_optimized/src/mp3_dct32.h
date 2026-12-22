#ifndef MP3_DCT32_H
#define MP3_DCT32_H

static inline void dct16(const float in[16], float out[16]);

static inline void dct4(const float in[4], float out[4]) {
    static const float c1 = 0.5411961001f; /* 1/(2*cos(pi/8)) */
    static const float c3 = 1.3065629649f; /* 1/(2*cos(3*pi/8)) */
    static const float c2 = 0.7071067812f; /* 1/(2*cos(pi/4)) */
    float e0 = in[0] + in[3], e1 = in[1] + in[2];
    float o0 = (in[0] - in[3]) * c1, o1 = (in[1] - in[2]) * c3;
    float E0 = e0 + e1, E1 = (e0 - e1) * c2;
    float O0 = o0 + o1, O1 = (o0 - o1) * c2;
    out[0] = E0; out[2] = E1;
    out[1] = O0 + O1; out[3] = O1;
}

static inline void dct8(const float in[8], float out[8]) {
    static const float c[4] = {0.5097955791f, 0.6013448869f, 0.8999762231f, 2.5629154477f};
    float ev[4], od[4], E[4], O[4];
    for (int i = 0; i < 4; i++) { ev[i] = in[i] + in[7-i]; od[i] = (in[i] - in[7-i]) * c[i]; }
    dct4(ev, E); dct4(od, O);
    out[0] = E[0]; out[2] = E[1]; out[4] = E[2]; out[6] = E[3];
    out[1] = O[0] + O[1]; out[3] = O[1] + O[2]; out[5] = O[2] + O[3]; out[7] = O[3];
}

static inline void dct16(const float in[16], float out[16]) {
    static const float c[8] = {0.5024192862f, 0.5224986149f, 0.5669440348f, 0.6468217834f, 0.7881546235f, 1.0606776860f, 1.7224470982f, 5.1011486187f};
    float ev[8], od[8], E[8], O[8];
    for (int i = 0; i < 8; i++) { ev[i] = in[i] + in[15-i]; od[i] = (in[i] - in[15-i]) * c[i]; }
    dct8(ev, E); dct8(od, O);
    for (int i = 0; i < 8; i++) out[2*i] = E[i];
    for (int i = 0; i < 7; i++) out[2*i+1] = O[i] + O[i+1];
    out[15] = O[7];
}

static inline void fast_polyphase_matrix(const float in[32], float V[64]) {
    static const float c[16] = {0.5006029982f, 0.5054709599f, 0.5154473099f, 0.5310425911f, 0.5531038960f, 0.5829349682f, 0.6225041230f, 0.6748083415f, 0.7445362710f, 0.8393496454f, 0.9725682379f, 1.1694399334f, 1.4841646163f, 2.0577810100f, 3.4076084185f, 10.1900081235f};
    float ev[16], od[16], E[16], O[16], Y[32];
    for (int i = 0; i < 16; i++) { ev[i] = in[i] + in[31-i]; od[i] = (in[i] - in[31-i]) * c[i]; }
    dct16(ev, E); dct16(od, O);
    for (int i = 0; i < 16; i++) Y[2*i] = E[i];
    for (int i = 0; i < 15; i++) Y[2*i+1] = O[i] + O[i+1];
    Y[31] = O[15];
    V[16] = 0.0f;
    for (int i = 0; i < 16; i++) {
        V[i] = Y[16 + i];
        V[32 - i] = -Y[16 + i];
    }
    V[48] = -Y[0];
    for (int k = 1; k < 16; k++) {
        V[48 - k] = -Y[k];
        V[48 + k] = -Y[k];
    }
}

#endif /* MP3_DCT32_H */
