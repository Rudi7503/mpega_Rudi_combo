/*
 * mp3_synth.c
 *
 * MP3 Layer III Synthesis:
 *   - 18-point IMDCT (long blocks) with frequency inversion for odd subbands
 *   - Standard ISO/IEC 11172-3 windowing
 *   - Overlap-add buffer: 18 samples per subband carried across granules
 *   - 32-band polyphase synthesis filterbank with the standard D[512] table
 *
 * Public API:
 *   void mp3_synthesize_granule(float in[32][18], int16_t *pcm_out, int channels);
 *
 * This is a highly optimized, clean, self-contained, pure ANSI C implementation
 * suitable for Amiga (Big Endian) and Apollo 68080.
 */

#include <stdint.h>
#include <string.h>
#include "mp3_def.h"
#ifdef MPEGA_LIBRARY_BUILD
static double lib_cos(double x)
{
    const double two_pi = 6.28318530717958647692;
    const double pi     = 3.14159265358979323846;
    const double half_pi = 1.57079632679489661923;
    if (x < 0.0) x = -x;
    long k = (long)(x / two_pi);
    x -= (double)k * two_pi;
    if (x > pi) x = two_pi - x;
    int sign = 1;
    if (x > half_pi) { x = pi - x; sign = -1; }
    double x2 = x * x;
    double res = 1.0 - x2 * (0.5 - x2 * ((1.0 / 24.0) - x2 * ((1.0 / 720.0) - x2 * ((1.0 / 40320.0) - x2 * ((1.0 / 3628800.0) - x2 * (1.0 / 479001600.0))))));
    return sign * res;
}
static double lib_sin(double x)
{
    return lib_cos(1.57079632679489661923 - x);
}
#define cos lib_cos
#define sin lib_sin
#else
#include <math.h>
#endif
#include "mp3_dct32.h"
#include "mp3_dct32_int.h"

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

/* --------------------------------------------------------------------------
 * Constants & Buffers
 * -------------------------------------------------------------------------- */

#define NUM_SUBBANDS      32
#define IMDCT_LONG_LEN    18
#define OVERLAP_LEN       18
#define MAX_CHANNELS      2

/*
 * Polyphase synthesis filter window coefficients D[512].
 * Standard ISO/IEC 11172-3 window coefficients, scaled to int16_t.
 */
static const float D_table[512] = {
    -0.00000000f, -0.00001526f, -0.00001526f, -0.00001526f, -0.00001526f, -0.00001526f, -0.00001526f, -0.00003052f,
    -0.00003052f, -0.00003052f, -0.00003052f, -0.00004578f, -0.00004578f, -0.00006104f, -0.00006104f, -0.00007629f,
    -0.00007629f, -0.00009155f, -0.00010681f, -0.00010681f, -0.00012207f, -0.00013733f, -0.00015259f, -0.00016785f,
    -0.00019836f, -0.00021362f, -0.00024414f, -0.00025940f, -0.00028992f, -0.00032043f, -0.00036621f, -0.00039673f,
    -0.00044250f, -0.00047302f, -0.00053406f, -0.00057983f, -0.00062561f, -0.00068665f, -0.00074768f, -0.00080872f,
    -0.00088501f, -0.00096130f, -0.00103760f, -0.00111389f, -0.00120544f, -0.00129700f, -0.00138855f, -0.00148010f,
    -0.00158691f, -0.00169373f, -0.00178528f, -0.00190735f, -0.00201416f, -0.00212097f, -0.00224304f, -0.00234985f,
    -0.00245667f, -0.00257874f, -0.00268555f, -0.00279236f, -0.00289917f, -0.00299072f, -0.00308228f, -0.00317383f,
    -0.00325012f, -0.00332642f, -0.00338745f, -0.00343323f, -0.00346375f, -0.00347900f, -0.00347900f, -0.00346375f,
    -0.00341797f, -0.00337219f, -0.00328064f, -0.00317383f, -0.00305176f, -0.00288391f, -0.00270081f, -0.00248718f,
    -0.00222778f, -0.00193787f, -0.00161743f, -0.00126648f, -0.00086975f, -0.00044250f, -0.00003052f, 0.00054932f,
    0.00109863f, 0.00169373f, 0.00233459f, 0.00300598f, 0.00372314f, 0.00448608f, 0.00529480f, 0.00611877f,
    0.00700378f, 0.00791931f, 0.00886536f, 0.00984192f, 0.01084900f, 0.01188660f, 0.01293945f, 0.01402283f,
    0.01512146f, 0.01623535f, 0.01734924f, 0.01846313f, 0.01957703f, 0.02069092f, 0.02178955f, 0.02285767f,
    0.02391052f, 0.02493286f, 0.02590942f, 0.02684021f, 0.02772522f, 0.02853394f, 0.02928162f, 0.02993774f,
    0.03053284f, 0.03100586f, 0.03138733f, 0.03166199f, 0.03181458f, 0.03184509f, 0.03173828f, 0.03147888f,
    0.03108215f, 0.03051758f, 0.02978516f, 0.02888489f, 0.02780151f, 0.02653503f, 0.02508545f, 0.02342224f,
    0.02157593f, 0.01953125f, 0.01725769f, 0.01480103f, 0.01211548f, 0.00923157f, 0.00613403f, 0.00282288f,
    0.00068665f, -0.00439453f, -0.00831604f, -0.01242065f, -0.01670837f, -0.02117920f, -0.02581787f, -0.03060913f,
    -0.03555298f, -0.04063416f, -0.04583740f, -0.05113220f, -0.05653381f, -0.06199646f, -0.06752014f, -0.07305908f,
    -0.07862854f, -0.08418274f, -0.08970642f, -0.09516907f, -0.10054016f, -0.10581970f, -0.11094666f, -0.11592102f,
    -0.12069702f, -0.12525940f, -0.12956238f, -0.13359070f, -0.13729858f, -0.14067078f, -0.14367676f, -0.14625549f,
    -0.14842224f, -0.15011597f, -0.15130615f, -0.15196228f, -0.15206909f, -0.15159607f, -0.15049744f, -0.14877319f,
    -0.14636230f, -0.14326477f, -0.13945007f, -0.13488770f, -0.12957764f, -0.12347412f, -0.11657715f, -0.10885620f,
    -0.10031128f, -0.09092712f, -0.08068848f, -0.06959534f, -0.05761719f, -0.04478455f, -0.03108215f, -0.01651001f,
    -0.00106812f, 0.01522827f, 0.03237915f, 0.05035400f, 0.06916809f, 0.08877563f, 0.10916138f, 0.13031006f,
    0.15220642f, 0.17478943f, 0.19805908f, 0.22198486f, 0.24650574f, 0.27159119f, 0.29721069f, 0.32331848f,
    0.34986877f, 0.37680054f, 0.40408325f, 0.43165588f, 0.45947266f, 0.48747253f, 0.51560974f, 0.54382324f,
    0.57203674f, 0.60021973f, 0.62829590f, 0.65621948f, 0.68391418f, 0.71131897f, 0.73837280f, 0.76502991f,
    0.79121399f, 0.81686401f, 0.84194946f, 0.86636353f, 0.89009094f, 0.91305542f, 0.93519592f, 0.95648193f,
    0.97685242f, 0.99624634f, 1.01461792f, 1.03193665f, 1.04815674f, 1.06321716f, 1.07711792f, 1.08978271f,
    1.10121155f, 1.11137390f, 1.12022400f, 1.12774658f, 1.13392639f, 1.13876343f, 1.14221191f, 1.14428711f,
    1.14498901f, 1.14428711f, 1.14221191f, 1.13876343f, 1.13392639f, 1.12774658f, 1.12022400f, 1.11137390f,
    1.10121155f, 1.08978271f, 1.07711792f, 1.06321716f, 1.04815674f, 1.03193665f, 1.01461792f, 0.99624634f,
    0.97685242f, 0.95648193f, 0.93519592f, 0.91305542f, 0.89009094f, 0.86636353f, 0.84194946f, 0.81686401f,
    0.79121399f, 0.76502991f, 0.73837280f, 0.71131897f, 0.68391418f, 0.65621948f, 0.62829590f, 0.60021973f,
    0.57203674f, 0.54382324f, 0.51560974f, 0.48747253f, 0.45947266f, 0.43165588f, 0.40408325f, 0.37680054f,
    0.34986877f, 0.32331848f, 0.29721069f, 0.27159119f, 0.24650574f, 0.22198486f, 0.19805908f, 0.17478943f,
    0.15220642f, 0.13031006f, 0.10916138f, 0.08877563f, 0.06916809f, 0.05035400f, 0.03237915f, 0.01522827f,
    -0.00106812f, -0.01651001f, -0.03108215f, -0.04478455f, -0.05761719f, -0.06959534f, -0.08068848f, -0.09092712f,
    -0.10031128f, -0.10885620f, -0.11657715f, -0.12347412f, -0.12957764f, -0.13488770f, -0.13945007f, -0.14326477f,
    -0.14636230f, -0.14877319f, -0.15049744f, -0.15159607f, -0.15206909f, -0.15196228f, -0.15130615f, -0.15011597f,
    -0.14842224f, -0.14625549f, -0.14367676f, -0.14067078f, -0.13729858f, -0.13359070f, -0.12956238f, -0.12525940f,
    -0.12069702f, -0.11592102f, -0.11094666f, -0.10581970f, -0.10054016f, -0.09516907f, -0.08970642f, -0.08418274f,
    -0.07862854f, -0.07305908f, -0.06752014f, -0.06199646f, -0.05653381f, -0.05113220f, -0.04583740f, -0.04063416f,
    -0.03555298f, -0.03060913f, -0.02581787f, -0.02117920f, -0.01670837f, -0.01242065f, -0.00831604f, -0.00439453f,
    0.00068665f, 0.00282288f, 0.00613403f, 0.00923157f, 0.01211548f, 0.01480103f, 0.01725769f, 0.01953125f,
    0.02157593f, 0.02342224f, 0.02508545f, 0.02653503f, 0.02780151f, 0.02888489f, 0.02978516f, 0.03051758f,
    0.03108215f, 0.03147888f, 0.03173828f, 0.03184509f, 0.03181458f, 0.03166199f, 0.03138733f, 0.03100586f,
    0.03053284f, 0.02993774f, 0.02928162f, 0.02853394f, 0.02772522f, 0.02684021f, 0.02590942f, 0.02493286f,
    0.02391052f, 0.02285767f, 0.02178955f, 0.02069092f, 0.01957703f, 0.01846313f, 0.01734924f, 0.01623535f,
    0.01512146f, 0.01402283f, 0.01293945f, 0.01188660f, 0.01084900f, 0.00984192f, 0.00886536f, 0.00791931f,
    0.00700378f, 0.00611877f, 0.00529480f, 0.00448608f, 0.00372314f, 0.00300598f, 0.00233459f, 0.00169373f,
    0.00109863f, 0.00054932f, -0.00003052f, -0.00044250f, -0.00086975f, -0.00126648f, -0.00161743f, -0.00193787f,
    -0.00222778f, -0.00248718f, -0.00270081f, -0.00288391f, -0.00305176f, -0.00317383f, -0.00328064f, -0.00337219f,
    -0.00341797f, -0.00346375f, -0.00347900f, -0.00347900f, -0.00346375f, -0.00343323f, -0.00338745f, -0.00332642f,
    -0.00325012f, -0.00317383f, -0.00308228f, -0.00299072f, -0.00289917f, -0.00279236f, -0.00268555f, -0.00257874f,
    -0.00245667f, -0.00234985f, -0.00224304f, -0.00212097f, -0.00201416f, -0.00190735f, -0.00178528f, -0.00169373f,
    -0.00158691f, -0.00148010f, -0.00138855f, -0.00129700f, -0.00120544f, -0.00111389f, -0.00103760f, -0.00096130f,
    -0.00088501f, -0.00080872f, -0.00074768f, -0.00068665f, -0.00062561f, -0.00057983f, -0.00053406f, -0.00047302f,
    -0.00044250f, -0.00039673f, -0.00036621f, -0.00032043f, -0.00028992f, -0.00025940f, -0.00024414f, -0.00021362f,
    -0.00019836f, -0.00016785f, -0.00015259f, -0.00013733f, -0.00012207f, -0.00010681f, -0.00010681f, -0.00009155f,
    -0.00007629f, -0.00007629f, -0.00006104f, -0.00006104f, -0.00004578f, -0.00004578f, -0.00003052f, -0.00003052f,
    -0.00003052f, -0.00003052f, -0.00001526f, -0.00001526f, -0.00001526f, -0.00001526f, -0.00001526f, -0.00001526f
};

/* Channel states to persist across granules */
static float overlap[MAX_CHANNELS][NUM_SUBBANDS][OVERLAP_LEN];
static int32_t overlap_q16[MAX_CHANNELS][NUM_SUBBANDS][OVERLAP_LEN];
static int32_t sine_window_q30[4][36];
static int32_t sine_window_q31[4][36];
static int32_t imdct12_win_c0_q30[6][6];
static int32_t imdct12_win_c1_q30[6][6];
#ifdef __AMIGA__
static int16_t V_delay[MAX_CHANNELS][1024];
extern void mp3_synth_window_ammx(const int16_t *u_q13, const int16_t *d_q14, int16_t *pcm32_out);
extern void mp3_synth_window_direct_ammx(const int16_t *V_base, int vp, const int16_t *d_q14, int16_t *pcm_dst, int channels);
#include "mp3_window.h"
static int16_t D_q14[512];
static int32_t D_mac[512] __attribute__((aligned(8)));
#else
static float V_delay[MAX_CHANNELS][1024];
#endif
static int   V_pos[MAX_CHANNELS] = {0, 0};

/* Lookup tables precomputed during initialization */
static int tables_initialized = 0;
static float imdct_cos[36][18];
static float imdct12_cos[12][6];
static float sine_window[4][36];
static float short_window[12];
static float matrix_cos[64][32];
static int32_t imdct_c0_q30[9][18];
static int32_t imdct_c1_q30[9][18];
#ifdef __AMIGA__
static int32_t dct32_even_e_lo_q27[4][8];
static int32_t dct32_even_e_hi_q27[4][8];
static int32_t dct32_even_o_lo_q27[4][8];
static int32_t dct32_even_o_hi_q27[4][8];
static int32_t dct32_odd_lo_q27[8][16];
static int32_t dct32_odd_hi_q27[8][16];
static int16_t dct32_ammx_q15[384] __attribute__((aligned(8)));
static int16_t imdct_ammx_q15[400] __attribute__((aligned(8)));
extern uint32_t mp3_imdct36_all_ammx(const int32_t in_q18[32][18],
                                     const int16_t *imdct_ammx_q15,
                                     const int32_t win_q31[36],
                                     int32_t ov_ch[32][18],
                                     int16_t ts_q11[18][32],
                                     uint32_t ov_mask,
                                     int s_limit);
extern void mp3_filterbank_18_ammx(const int16_t time_samples_q11[18][32],
                                   int16_t V[1024],
                                   int *v_pos_ptr,
                                   const int16_t *packed_window,
                                   int16_t *pcm_out,
                                   int channels,
                                   const int16_t *dct32_ammx_q15);
extern void mp3_polyphase_dct32_mac(const int32_t in_q16[32],
                                    int16_t V[64],
                                    const int32_t *cos_ee_lo,
                                    const int32_t *cos_ee_hi,
                                    const int32_t *cos_eo_lo,
                                    const int32_t *cos_eo_hi,
                                    const int32_t *cos_odd_lo,
                                    const int32_t *cos_odd_hi);
extern void mp3_filterbank_18_asm(const int32_t time_samples_q16[18][32],
                                  int16_t V[1024],
                                  int *v_pos_ptr,
                                  const int16_t *d_q14,
                                  int16_t *pcm_dst,
                                  int channels,
                                  const int32_t *const cos_ptrs[6]);
extern void mp3_imdct36_mac(const int32_t in_q18[18],
                            const int32_t c0_q30[9][18],
                            const int32_t c1_q30[9][18],
                            int32_t sum0_q16[9],
                            int32_t sum1_q16[9]);
extern void mp3_imdct36_win_mac(const int32_t in_q18[18],
                                const int32_t c0_q30[9][18],
                                const int32_t c1_q30[9][18],
                                const int32_t win_q31[36],
                                int32_t Y_q16[36]);
extern void mp3_imdct36_win_ov_mac(const int32_t in_q18[18],
                                   const int32_t c0_q30[9][18],
                                   const int32_t c1_q30[9][18],
                                   const int32_t win_q31[36],
                                   int32_t ov[18],
                                   int32_t *ts_col,
                                   int odd_s);
extern uint32_t mp3_imdct36_all_asm(const int32_t in_q18[32][18],
                                    const int32_t c0_q30[9][18],
                                    const int32_t c1_q30[9][18],
                                    const int32_t win_q31[36],
                                    int32_t ov_ch[32][18],
                                    int32_t time_samples_q16[18][32],
                                    uint32_t ov_mask,
                                    int s_limit);
extern void mp3_imdct12_mac(const int32_t in_q18[18],
                            const int32_t c0_q30[6][6],
                            const int32_t c1_q30[6][6],
                            int32_t Y_q16[36]);
#else
static void mp3_imdct36_mac(const int32_t in_q18[18],
                            const int32_t c0_q30[9][18],
                            const int32_t c1_q30[9][18],
                            int32_t sum0_q16[9],
                            int32_t sum1_q16[9]) {
    for (int i = 0; i < 9; i++) {
        int64_t a0 = 0, a1 = 0;
        for (int k = 0; k < 18; k++) {
            a0 += (int64_t)in_q18[k] * (int64_t)c0_q30[i][k];
            a1 += (int64_t)in_q18[k] * (int64_t)c1_q30[i][k];
        }
        sum0_q16[i] = (int32_t)(a0 >> 32);
        sum1_q16[i] = (int32_t)(a1 >> 32);
    }
}
#endif

/* --------------------------------------------------------------------------
 * Core Math Initialization
 * -------------------------------------------------------------------------- */
static void init_synthesis_tables(void) {
    if (tables_initialized) {
        return;
    }

    /* Precompute 18-point IMDCT Cosines and 4 ISO Windows */
    for (int i = 0; i < 36; i++) {
        for (int k = 0; k < 18; k++) {
            imdct_cos[i][k] = (float)cos((M_PI / 72.0) * (2.0 * i + 19.0) * (2.0 * k + 1.0));
        }
        sine_window[0][i] = (float)sin((M_PI / 36.0) * (i + 0.5));
        /* Type 1: start */
        if (i < 18) sine_window[1][i] = sine_window[0][i];
        else if (i < 24) sine_window[1][i] = 1.0f;
        else if (i < 30) sine_window[1][i] = (float)sin((M_PI / 12.0) * (i - 18 + 0.5));
        else sine_window[1][i] = 0.0f;
        /* Type 3: stop */
        if (i < 6) sine_window[3][i] = 0.0f;
        else if (i < 12) sine_window[3][i] = (float)sin((M_PI / 12.0) * (i - 6 + 0.5));
        else if (i < 18) sine_window[3][i] = 1.0f;
        else sine_window[3][i] = sine_window[0][i];
        sine_window[2][i] = 0.0f;
    }

    /* Precompute 6-point (12-out) Short IMDCT Cosines and Window */
    for (int i = 0; i < 12; i++) {
        for (int k = 0; k < 6; k++) {
            imdct12_cos[i][k] = (float)cos((M_PI / 24.0) * (2.0 * i + 7.0) * (2.0 * k + 1.0));
        }
        short_window[i] = (float)sin((M_PI / 12.0) * (i + 0.5));
    }

    /* Precompute Filterbank Matrix Cosines */
    for (int i = 0; i < 64; i++) {
        for (int j = 0; j < 32; j++) {
            matrix_cos[i][j] = (float)cos((M_PI / 64.0) * (16 + i) * (2 * j + 1));
        }
    }

    for (int i = 0; i < 9; i++) {
        for (int k = 0; k < 18; k++) {
            double c0 = cos((M_PI / 72.0) * (2.0 * i + 19.0) * (2.0 * k + 1.0));
            double c1 = cos((M_PI / 72.0) * (2.0 * (18 + i) + 19.0) * (2.0 * k + 1.0));
            imdct_c0_q30[i][k] = (int32_t)(c0 * 1073741824.0);
            imdct_c1_q30[i][k] = (int32_t)(c1 * 1073741824.0);
        }
    }

    /* Clear persistent states */
    memset(overlap, 0, sizeof(overlap));
    memset(overlap_q16, 0, sizeof(overlap_q16));
    for (int bt = 0; bt < 4; bt++) {
        for (int i = 0; i < 36; i++) {
            sine_window_q30[bt][i] = (int32_t)((double)sine_window[bt][i] * 1073741824.0);
            double v31 = (double)sine_window[bt][i] * 2147483648.0;
            if (v31 > 2147483647.0) v31 = 2147483647.0;
            sine_window_q31[bt][i] = (int32_t)v31;
        }
    }
    for (int i = 0; i < 6; i++) {
        for (int k = 0; k < 6; k++) {
            imdct12_win_c0_q30[i][k] = (int32_t)((double)imdct12_cos[i][k] * (double)short_window[i] * 1073741824.0);
            imdct12_win_c1_q30[i][k] = (int32_t)((double)imdct12_cos[i + 6][k] * (double)short_window[i + 6] * 1073741824.0);
        }
    }
    memset(V_delay, 0, sizeof(V_delay));
    V_pos[0] = 0;
    V_pos[1] = 0;
#ifdef __AMIGA__
    for (int i = 0; i < 512; i++) {
        D_q14[i] = (int16_t)(D_table[i] * 16384.0f);
    }
    for (int p = 0; p < 16; p++) {
        for (int t = 0; t < 16; t++) {
            double sgn = ((t & 2) ? -268435456.0 : 268435456.0); /* Q28, odd pairs negated */
            D_mac[p * 32 + t]      = (int32_t)((double)D_table[t * 32 + p * 2]     * sgn);
            D_mac[p * 32 + 16 + t] = (int32_t)((double)D_table[t * 32 + p * 2 + 1] * sgn);
        }
    }
    for (int p = 0; p < 4; p++) {
        for (int j = 0; j < 8; j++) {
            double ang_base = M_PI * ((double)j + 0.5) / 32.0;
            dct32_even_e_lo_q27[p][j] = -(int32_t)(cos((double)(4 * p) * ang_base) * 536870912.0);
            dct32_even_e_hi_q27[p][j] =  (int32_t)(cos((double)(16 + 4 * p) * ang_base) * 536870912.0);
            dct32_even_o_lo_q27[p][j] = -(int32_t)(cos((double)(4 * p + 2) * ang_base) * 536870912.0);
            dct32_even_o_hi_q27[p][j] =  (int32_t)(cos((double)(16 + 4 * p + 2) * ang_base) * 536870912.0);
        }
    }
    for (int p = 0; p < 8; p++) {
        for (int j = 0; j < 16; j++) {
            double ang_base = M_PI * ((double)j + 0.5) / 32.0;
            dct32_odd_lo_q27[p][j]  = -(int32_t)(cos((double)(2 * p + 1) * ang_base) * 536870912.0);
            dct32_odd_hi_q27[p][j]  =  (int32_t)(cos((double)(16 + 2 * p + 1) * ang_base) * 536870912.0);
        }
    }
    /* PMULH rounds toward minus infinity. For odd taps use -c and
       subtract the high word: -floor(-x) = ceil(x). Exact products
       (including silence) stay exact. No extra work in the hot loop. */
    /* Packed 4-wide Q15 tables for 100%-AMMX DCT32 */
    for (int j = 0; j < 8; j++) {
        const double scale = (j & 1) ? -32767.0 : 32767.0;
        double ang_base = M_PI * ((double)j + 0.5) / 32.0;
        for (int p = 0; p < 4; p++) {
            dct32_ammx_q15[j * 8 + p]          = (int16_t)(-cos((double)(4 * p) * ang_base) * scale);
            dct32_ammx_q15[j * 8 + 4 + p]      = (int16_t)( cos((double)(16 + 4 * p) * ang_base) * scale);
            dct32_ammx_q15[64 + j * 8 + p]     = (int16_t)(-cos((double)(4 * p + 2) * ang_base) * scale);
            dct32_ammx_q15[64 + j * 8 + 4 + p] = (int16_t)( cos((double)(16 + 4 * p + 2) * ang_base) * scale);
        }
    }
    for (int j = 0; j < 16; j++) {
        const double scale = (j & 1) ? -32767.0 : 32767.0;
        double ang_base = M_PI * ((double)j + 0.5) / 32.0;
        for (int p = 0; p < 8; p++) {
            dct32_ammx_q15[128 + j * 16 + p]     = (int16_t)(-cos((double)(2 * p + 1) * ang_base) * scale);
            dct32_ammx_q15[128 + j * 16 + 8 + p] = (int16_t)( cos((double)(16 + 2 * p + 1) * ang_base) * scale);
        }
    }
    /* Packed 4-wide Q15 tables for 100%-AMMX IMDCT36 (18 taps * 20 int16_t) */
    for (int k = 0; k < 18; k++) {
        const double scale = (k & 1) ? -32767.0 : 32767.0;
        for (int i = 0; i < 8; i++) {
            double c0 = cos((M_PI / 72.0) * (2.0 * i + 19.0) * (2.0 * k + 1.0));
            double c1 = cos((M_PI / 72.0) * (2.0 * (18 + i) + 19.0) * (2.0 * k + 1.0));
            imdct_ammx_q15[k * 20 + i]     = (int16_t)(c0 * scale);
            imdct_ammx_q15[k * 20 + 8 + i] = (int16_t)(c1 * scale);
        }
        double c0_8 = cos((M_PI / 72.0) * (2.0 * 8 + 19.0) * (2.0 * k + 1.0));
        double c1_8 = cos((M_PI / 72.0) * (2.0 * (18 + 8) + 19.0) * (2.0 * k + 1.0));
        imdct_ammx_q15[k * 20 + 16] = (int16_t)(c0_8 * scale);
        imdct_ammx_q15[k * 20 + 17] = (int16_t)(c1_8 * scale);
        imdct_ammx_q15[k * 20 + 18] = 0;
        imdct_ammx_q15[k * 20 + 19] = 0;
    }
#endif

    tables_initialized = 1;
}

/* --------------------------------------------------------------------------
 * Synthesis Filterbank Implementation (Ringbuffer + Matrix Symmetry + AMMX)
 * -------------------------------------------------------------------------- */
#ifdef __AMIGA__
static inline int16_t clamp_q11(float v) {
    int32_t x = (int32_t)(v * 2048.0f);
    if (x > 32767) return 32767;
    if (x < -32768) return -32768;
    return (int16_t)x;
}
#else
static void apply_synthesis_filterbank(const float subband_samples[32], float V[1024], int *v_pos_ptr, int16_t *pcm_out, int channels, int ch, int time_step) {
    /* 1. Advance ringbuffer backwards by 64 (zero-copy replacement for memmove) */
    int vp = (*v_pos_ptr - 64) & 1023;
    *v_pos_ptr = vp;
    float *Vcur = &V[vp];

    /* 2. Compute Vcur[0..63] using matrix cosine symmetry (32 rows instead of 64) */
    for (int i = 0; i < 16; i++) {
        float sum = 0.0f;
        const float *mc = matrix_cos[i];
        for (int j = 0; j < 32; j++) {
            sum += subband_samples[j] * mc[j];
        }
        Vcur[i] = sum;
        Vcur[32 - i] = -sum;
    }
    Vcur[16] = 0.0f;

    for (int i = 33; i < 48; i++) {
        float sum = 0.0f;
        const float *mc = matrix_cos[i];
        for (int j = 0; j < 32; j++) {
            sum += subband_samples[j] * mc[j];
        }
        Vcur[i] = sum;
        Vcur[96 - i] = sum;
    }
    {
        float sum48 = 0.0f;
        for (int j = 0; j < 32; j++) {
            sum48 -= subband_samples[j];
        }
        Vcur[48] = sum48;
    }

    static float U[512];
    for (int i = 0; i < 8; i++) {
        float sign = (i & 1) ? -1.0f : 1.0f;
        const float *v0 = &V[(vp + i * 128) & 1023];
        const float *v1 = &V[(vp + i * 128 + 96) & 1023];
        for (int j = 0; j < 32; j++) {
            U[i * 64 + j] = sign * v0[j];
            U[i * 64 + 32 + j] = sign * v1[j];
        }
    }

    for (int j = 0; j < 32; j++) {
        float sum = 0.0f;
        for (int i = 0; i < 16; i++) {
            sum += U[j + 32 * i] * D_table[j + 32 * i];
        }

        int32_t sample = (int32_t)(sum * 32768.0f);
        if (sample > 32767) sample = 32767; else if (sample < -32768) sample = -32768;
        pcm_out[(time_step * 32 + j) * channels + ch] = (int16_t)sample;
    }
}
#endif

/* --------------------------------------------------------------------------
 * Public API
 * -------------------------------------------------------------------------- */
void mp3_synthesize_granule_bt(float in[32][18], int16_t *pcm_out, int channels, int block_type, int mixed_block_flag) {
    static int current_channel = 0;
    int ch = current_channel;
    current_channel = (current_channel + 1) % channels;

    if (!tables_initialized) {
        init_synthesis_tables();
    }

    /* 1. Perform IMDCT, windowing, overlap-add, and frequency inversion per subband (pure Q16) */
    static int32_t time_samples_q16[18][32];
    int bt_norm = (block_type >= 0 && block_type <= 3) ? block_type : 0;

    for (int s = 0; s < NUM_SUBBANDS; s++) {
        int32_t Y_q16[36];
        int use_short = (bt_norm == 2) && (!mixed_block_flag || s >= 2);
        int win_idx = (bt_norm == 2 && mixed_block_flag && s < 2) ? 0 : bt_norm;

        if (use_short) {
            float Y[36];
            int w;
            memset(Y, 0, sizeof(Y));
            for (w = 0; w < 3; w++) {
                for (int i = 0; i < 12; i++) {
                    float sum = 0.0f;
                    for (int k = 0; k < 6; k++) {
                        sum += in[s][k * 3 + w] * imdct12_cos[i][k];
                    }
                    Y[6 + w * 6 + i] += sum * short_window[i];
                }
            }
            for (int i = 0; i < 36; i++) {
                Y_q16[i] = (int32_t)(Y[i] * 65536.0f);
            }
        } else {
            const float *in_s = in[s];
            const uint32_t *in_u = (const uint32_t *)in_s;
            uint32_t nz = 0;
            for (int k = 0; k < 18; k++) nz |= (in_u[k] & 0x7FFFFFFFU);
            if (nz == 0) {
                int32_t *ov = overlap_q16[ch][s];
                if (s & 1) {
                    for (int i = 0; i < 18; i++) {
                        int32_t val = ov[i];
                        time_samples_q16[i][s] = (i & 1) ? -val : val;
                        ov[i] = 0;
                    }
                } else {
                    for (int i = 0; i < 18; i++) {
                        time_samples_q16[i][s] = ov[i];
                        ov[i] = 0;
                    }
                }
                continue;
            }
            const int32_t *win_q30 = sine_window_q30[win_idx];
            int32_t in_q18[18];
            int32_t sum0_q16[9], sum1_q16[9];
            for (int k = 0; k < 18; k++) {
                in_q18[k] = (int32_t)(in_s[k] * 262144.0f);
            }
            mp3_imdct36_mac(in_q18, imdct_c0_q30, imdct_c1_q30, sum0_q16, sum1_q16);
            for (int i = 0; i < 9; i++) {
                int32_t s0 = sum0_q16[i];
                int32_t s1 = sum1_q16[i];
#ifdef __AMIGA__
                int32_t h0, l0, h1, l1, h2, l2, h3, l3;
                l0 = s0;  __asm__ ("muls.l %2,%0:%1\n\tlsl.l #2,%0" : "=&d"(h0), "+d"(l0) : "d"(win_q30[i])      : "cc");
                l1 = -s0; __asm__ ("muls.l %2,%0:%1\n\tlsl.l #2,%0" : "=&d"(h1), "+d"(l1) : "d"(win_q30[17 - i]) : "cc");
                l2 = s1;  __asm__ ("muls.l %2,%0:%1\n\tlsl.l #2,%0" : "=&d"(h2), "+d"(l2) : "d"(win_q30[18 + i]) : "cc");
                l3 = s1;  __asm__ ("muls.l %2,%0:%1\n\tlsl.l #2,%0" : "=&d"(h3), "+d"(l3) : "d"(win_q30[35 - i]) : "cc");
                Y_q16[i]      = h0;
                Y_q16[17 - i] = h1;
                Y_q16[18 + i] = h2;
                Y_q16[35 - i] = h3;
#else
                Y_q16[i]      = (int32_t)(((int64_t) s0 * win_q30[i]) >> 30);
                Y_q16[17 - i] = (int32_t)(((int64_t)-s0 * win_q30[17 - i]) >> 30);
                Y_q16[18 + i] = (int32_t)(((int64_t) s1 * win_q30[18 + i]) >> 30);
                Y_q16[35 - i] = (int32_t)(((int64_t) s1 * win_q30[35 - i]) >> 30);
#endif
            }
        }

        /* Overlap-add with preserved history + Frequency inversion for odd subbands/samples */
        int32_t *ov = overlap_q16[ch][s];
        if (s & 1) {
            for (int i = 0; i < 18; i++) {
                int32_t val = Y_q16[i] + ov[i];
                time_samples_q16[i][s] = (i & 1) ? -val : val;
                ov[i] = Y_q16[i + 18];
            }
        } else {
            for (int i = 0; i < 18; i++) {
                time_samples_q16[i][s] = Y_q16[i] + ov[i];
                ov[i] = Y_q16[i + 18];
            }
        }
    }

    /* 2. Run synthesis filterbank 18 times for this granule (contiguous time_samples_q16[t]) */
#ifdef __AMIGA__
    {
        const int32_t *const cos_ptrs[6] = {
            &dct32_even_e_lo_q27[0][0],
            &dct32_even_e_hi_q27[0][0],
            &dct32_even_o_lo_q27[0][0],
            &dct32_even_o_hi_q27[0][0],
            &dct32_odd_lo_q27[0][0],
            &dct32_odd_hi_q27[0][0]
        };
        mp3_filterbank_18_asm(time_samples_q16, V_delay[ch], &V_pos[ch], D_q14, pcm_out + ch, channels, cos_ptrs);
    }
#else
    for (int t = 0; t < 18; t++) {
        float sb_f[32];
        for (int s = 0; s < 32; s++) sb_f[s] = (float)time_samples_q16[t][s] * (1.0f / 65536.0f);
        apply_synthesis_filterbank(sb_f, V_delay[ch], &V_pos[ch], pcm_out, channels, ch, t);
    }
#endif
}

void mp3_synth_init_tables_public(void) {
    init_synthesis_tables();
}

#ifdef __AMIGA__
extern void mp3_zero_ammx(void *dst, int count_32b_blocks);
static __attribute__((noinline)) void synth_granule_hq(MP3SynthState *st, int ch, const int32_t in_q18[32][18],
                                                        int16_t *pcm_ch_out, int block_type, int mixed_block_flag, int nz_end) {
    int32_t time_samples_q16[18][32] __attribute__((aligned(8)));
    mp3_zero_ammx(time_samples_q16, 72); /* 72 * 32B = 2304B via AMMX */
    int bt_norm = (block_type >= 0 && block_type <= 3) ? block_type : 0;
    uint32_t mask = st->ov_nonzero_mask[ch];
    int s_limit = (nz_end + 17) / 18 + 1;
    if (s_limit > NUM_SUBBANDS) s_limit = NUM_SUBBANDS;

    if (bt_norm != 2) {
        mask = mp3_imdct36_all_asm(in_q18, imdct_c0_q30, imdct_c1_q30,
                                   sine_window_q31[bt_norm], st->overlap_q16[ch],
                                   time_samples_q16, mask, s_limit);
    } else {
        for (int s = 0; s < NUM_SUBBANDS; s++) {
            int32_t Y_q16[36];
            int use_short = (!mixed_block_flag || s >= 2);
            int win_idx = (mixed_block_flag && s < 2) ? 0 : bt_norm;
            const int32_t *in_s = in_q18[s];
            int32_t nz = 0;
            if (s < s_limit) {
                for (int k = 0; k < 18; k++) nz |= in_s[k];
            }
            if (nz == 0) {
                uint32_t bit = 1U << s;
                if (!(mask & bit)) {
                    if (s + 1 >= s_limit && (mask >> (s + 1)) == 0) break;
                    continue;
                }
                mask &= ~bit;
                int32_t *ov = st->overlap_q16[ch][s];
                if (s & 1) {
                    for (int i = 0; i < 18; i++) {
                        int32_t val = ov[i];
                        time_samples_q16[i][s] = (i & 1) ? -val : val;
                        ov[i] = 0;
                    }
                } else {
                    for (int i = 0; i < 18; i++) {
                        time_samples_q16[i][s] = ov[i];
                        ov[i] = 0;
                    }
                }
                continue;
            }
            mask |= (1U << s);
            if (use_short) {
                memset(Y_q16, 0, sizeof(Y_q16));
                mp3_imdct12_mac(in_s, imdct12_win_c0_q30, imdct12_win_c1_q30, Y_q16);
                int32_t *ov = st->overlap_q16[ch][s];
                if (s & 1) {
                    for (int i = 0; i < 18; i++) {
                        int32_t val = Y_q16[i] + ov[i];
                        time_samples_q16[i][s] = (i & 1) ? -val : val;
                        ov[i] = Y_q16[i + 18];
                    }
                } else {
                    for (int i = 0; i < 18; i++) {
                        time_samples_q16[i][s] = Y_q16[i] + ov[i];
                        ov[i] = Y_q16[i + 18];
                    }
                }
            } else {
                mp3_imdct36_win_ov_mac(in_s, imdct_c0_q30, imdct_c1_q30,
                                       sine_window_q31[win_idx],
                                       st->overlap_q16[ch][s], &time_samples_q16[0][s], s & 1);
            }
        }
    }
    st->ov_nonzero_mask[ch] = mask;
    {
        static const int32_t *const cos_ptrs[6] = {
            &dct32_even_e_lo_q27[0][0],
            &dct32_even_e_hi_q27[0][0],
            &dct32_even_o_lo_q27[0][0],
            &dct32_even_o_hi_q27[0][0],
            &dct32_odd_lo_q27[0][0],
            &dct32_odd_hi_q27[0][0]
        };
        mp3_filterbank_18_asm(time_samples_q16, (int16_t *)st->V_delay32[ch], &st->V_pos[ch], (const int16_t *)D_mac, pcm_ch_out, 1, cos_ptrs);
    }
    return;
}

static __attribute__((noinline)) void synth_granule_ammx(MP3SynthState *st, int ch, const int32_t in_q18[32][18],
                                                          int16_t *pcm_ch_out, int block_type, int mixed_block_flag, int nz_end) {
    int16_t time_samples_q11[18][32] __attribute__((aligned(8)));
    mp3_zero_ammx(time_samples_q11, 36); /* 36 * 32B = 1152B via AMMX */
    int bt_norm = (block_type >= 0 && block_type <= 3) ? block_type : 0;
    uint32_t mask = st->ov_nonzero_mask[ch];
    int s_limit = (nz_end + 17) / 18 + 1;
    if (s_limit > NUM_SUBBANDS) s_limit = NUM_SUBBANDS;

    if (bt_norm != 2) {
        mask = mp3_imdct36_all_ammx(in_q18, imdct_ammx_q15,
                                    sine_window_q31[bt_norm], st->overlap_q16[ch],
                                    time_samples_q11, mask, s_limit);
    } else {
        for (int s = 0; s < NUM_SUBBANDS; s++) {
            int32_t Y_q16[36];
            int use_short = (!mixed_block_flag || s >= 2);
            int win_idx = (mixed_block_flag && s < 2) ? 0 : bt_norm;
            const int32_t *in_s = in_q18[s];
            int32_t nz = 0;
            if (s < s_limit) {
                for (int k = 0; k < 18; k++) nz |= in_s[k];
            }

            if (nz == 0) {
                uint32_t bit = 1U << s;
                if (!(mask & bit)) {
                    if (s + 1 >= s_limit && (mask >> (s + 1)) == 0) {
                        break;
                    }
                    continue;
                }
                mask &= ~bit;
                int32_t *ov = st->overlap_q16[ch][s];
                if (s & 1) {
                    for (int i = 0; i < 18; i++) {
                        int32_t val = ov[i];
                        time_samples_q11[i][s] = (int16_t)(((i & 1) ? -val : val) >> 4);
                        ov[i] = 0;
                    }
                } else {
                    for (int i = 0; i < 18; i++) {
                        time_samples_q11[i][s] = (int16_t)(ov[i] >> 4);
                        ov[i] = 0;
                    }
                }
                continue;
            }

            mask |= (1U << s);
            if (use_short) {
                memset(Y_q16, 0, sizeof(Y_q16));
                mp3_imdct12_mac(in_s, imdct12_win_c0_q30, imdct12_win_c1_q30, Y_q16);
                int32_t *ov = st->overlap_q16[ch][s];
                if (s & 1) {
                    for (int i = 0; i < 18; i++) {
                        int32_t val = Y_q16[i] + ov[i];
                        time_samples_q11[i][s] = (int16_t)(((i & 1) ? -val : val) >> 4);
                        ov[i] = Y_q16[i + 18];
                    }
                } else {
                    for (int i = 0; i < 18; i++) {
                        time_samples_q11[i][s] = (int16_t)((Y_q16[i] + ov[i]) >> 4);
                        ov[i] = Y_q16[i + 18];
                    }
                }
            } else {
                int32_t tmp_ts[18][32];
                mp3_imdct36_win_ov_mac(in_s, imdct_c0_q30, imdct_c1_q30,
                                       sine_window_q31[win_idx],
                                       st->overlap_q16[ch][s], &tmp_ts[0][s], s & 1);
                for (int i = 0; i < 18; i++) {
                    time_samples_q11[i][s] = (int16_t)(tmp_ts[i][s] >> 4);
                }
            }
        }
    }
    st->ov_nonzero_mask[ch] = mask;

    mp3_filterbank_18_ammx(time_samples_q11, st->V_delay[ch], &st->V_pos[ch], window_ammx, pcm_ch_out, 1, dct32_ammx_q15);
}

void mp3_synthesize_granule_bt_q18_ctx(MP3SynthState *st, int ch, const int32_t in_q18[32][18],
                                       int16_t *pcm_ch_out, int block_type, int mixed_block_flag, int nz_end) {
    if (!tables_initialized) {
        init_synthesis_tables();
    }
    if (!st->fast_ammx) {
        synth_granule_hq(st, ch, in_q18, pcm_ch_out, block_type, mixed_block_flag, nz_end);
    } else {
        synth_granule_ammx(st, ch, in_q18, pcm_ch_out, block_type, mixed_block_flag, nz_end);
    }
}

void mp3_synth_filterbank_18_ctx(MP3SynthState *st, int ch, int16_t samples_q12[18][32],
                                 int16_t *pcm_ch_out) {
    if (!tables_initialized) {
        init_synthesis_tables();
    }
    mp3_filterbank_18_ammx(samples_q12, st->V_delay[ch], &st->V_pos[ch], window_ammx, pcm_ch_out, 1, dct32_ammx_q15);
}

void mp3_synth_filterbank_18_hq_ctx(MP3SynthState *st, int ch, const int32_t samples_q16[18][32],
                                    int16_t *pcm_ch_out) {
    if (!tables_initialized) {
        init_synthesis_tables();
    }
    const int32_t *const cos_ptrs[6] = {
        &dct32_even_e_lo_q27[0][0],
        &dct32_even_e_hi_q27[0][0],
        &dct32_even_o_lo_q27[0][0],
        &dct32_even_o_hi_q27[0][0],
        &dct32_odd_lo_q27[0][0],
        &dct32_odd_hi_q27[0][0]
    };
    mp3_filterbank_18_asm(samples_q16, (int16_t *)st->V_delay32[ch], &st->V_pos[ch], (const int16_t *)D_mac, pcm_ch_out, 1, cos_ptrs);
}
#endif

void mp3_synthesize_granule(float in[32][18], int16_t *pcm_out, int channels) {
    mp3_synthesize_granule_bt(in, pcm_out, channels, 0, 0);
}

#ifdef __AMIGA__
void mp3_synthesize_granule_bt_q18(const int32_t in_q18[32][18], int16_t *pcm_out, int channels, int block_type, int mixed_block_flag, int nz_end) {
    static int current_channel = 0;
    static uint32_t ov_nonzero_mask[MAX_CHANNELS] = {0, 0};
    int ch = current_channel;
    current_channel = (current_channel + 1) % channels;

    if (!tables_initialized) {
        init_synthesis_tables();
        ov_nonzero_mask[0] = 0;
        ov_nonzero_mask[1] = 0;
    }

    static int32_t time_samples_q16[18][32];
    memset(time_samples_q16, 0, sizeof(time_samples_q16));
    int bt_norm = (block_type >= 0 && block_type <= 3) ? block_type : 0;
    uint32_t mask = ov_nonzero_mask[ch];
    int s_limit = (nz_end + 17) / 18 + 1;
    if (s_limit > NUM_SUBBANDS) s_limit = NUM_SUBBANDS;

    if (bt_norm != 2) {
        mask = mp3_imdct36_all_asm(in_q18, imdct_c0_q30, imdct_c1_q30,
                                   sine_window_q31[bt_norm], overlap_q16[ch],
                                   time_samples_q16, mask, s_limit);
    } else {
    for (int s = 0; s < NUM_SUBBANDS; s++) {
        int32_t Y_q16[36];
        int use_short = (bt_norm == 2) && (!mixed_block_flag || s >= 2);
        int win_idx = (bt_norm == 2 && mixed_block_flag && s < 2) ? 0 : bt_norm;
        const int32_t *in_s = in_q18[s];
        int32_t nz = 0;
        if (s < s_limit) {
            for (int k = 0; k < 18; k++) nz |= in_s[k];
        }

        if (nz == 0) {
            uint32_t bit = 1U << s;
            if (!(mask & bit)) {
                if (s + 1 >= s_limit && (mask >> (s + 1)) == 0) {
                    break;
                }
                continue;
            }
            mask &= ~bit;
            int32_t *ov = overlap_q16[ch][s];
            if (s & 1) {
                for (int i = 0; i < 18; i++) {
                    int32_t val = ov[i];
                    time_samples_q16[i][s] = (i & 1) ? -val : val;
                    ov[i] = 0;
                }
            } else {
                for (int i = 0; i < 18; i++) {
                    time_samples_q16[i][s] = ov[i];
                    ov[i] = 0;
                }
            }
            continue;
        }

        mask |= (1U << s);
        if (use_short) {
            memset(Y_q16, 0, sizeof(Y_q16));
            mp3_imdct12_mac(in_s, imdct12_win_c0_q30, imdct12_win_c1_q30, Y_q16);
            int32_t *ov = overlap_q16[ch][s];
            if (s & 1) {
                for (int i = 0; i < 18; i++) {
                    int32_t val = Y_q16[i] + ov[i];
                    time_samples_q16[i][s] = (i & 1) ? -val : val;
                    ov[i] = Y_q16[i + 18];
                }
            } else {
                for (int i = 0; i < 18; i++) {
                    time_samples_q16[i][s] = Y_q16[i] + ov[i];
                    ov[i] = Y_q16[i + 18];
                }
            }
        } else {
            mp3_imdct36_win_ov_mac(in_s, imdct_c0_q30, imdct_c1_q30,
                                   sine_window_q31[win_idx],
                                   overlap_q16[ch][s], &time_samples_q16[0][s], s & 1);
        }
    }
    }
    ov_nonzero_mask[ch] = mask;

    {
        const int32_t *const cos_ptrs[6] = {
            &dct32_even_e_lo_q27[0][0],
            &dct32_even_e_hi_q27[0][0],
            &dct32_even_o_lo_q27[0][0],
            &dct32_even_o_hi_q27[0][0],
            &dct32_odd_lo_q27[0][0],
            &dct32_odd_hi_q27[0][0]
        };
        mp3_filterbank_18_asm(time_samples_q16, V_delay[ch], &V_pos[ch], D_q14, pcm_out + ch, channels, cos_ptrs);
    }
}
#endif