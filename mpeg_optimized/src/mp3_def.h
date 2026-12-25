#ifndef MP3_DEF_H
#define MP3_DEF_H

#include <stdint.h>
#include <stddef.h>
#include <stdio.h>

#define MP3_SYNC_WORD           0x7FF
#define MP3_GRANULES_PER_FRAME  2
#define MP3_SUBBANDS            32
#define MP3_SAMPLES_PER_SUBBAND 18
#define MP3_FRAME_SAMPLES       1152

/* Matches mp3_reader.c */
typedef struct {
    const uint8_t *data;
    int len;
    int bit_pos;
} BitStream;

typedef struct {
    int version;            /* 1 = MPEG-1, 0 = MPEG-2, -1 = Invalid */
    int layer;              /* 3 = Layer III */
    int error_protection;   /* 0 = CRC, 1 = No CRC */
    int bitrate_index;
    int bitrate_kbps;
    int sample_rate_index;
    int sample_rate;
    int padding;
    int private_bit;
    int channel_mode;
    int mode_extension;
    int copyright;
    int original;
    int emphasis;
    int channels;
    int frame_size;
    int side_info_size;
} MP3Header;

typedef struct {
    int part2_3_length;
    int big_values;
    int global_gain;
    int scalefac_compress;
    int window_switching_flag;
    int block_type;
    int mixed_block_flag;
    int table_select[3];
    int subblock_gain[3];
    int region0_count;
    int region1_count;
    int preflag;
    int scalefac_scale;
    int count1table_select;
    int scfsi;
    int sample_rate_idx;
    int granule_idx;
    int scfsi_band[4];
    int scalefac_l[23];
    int scalefac_s[13][3];
} GranuleInfo;

typedef GranuleInfo MP3GranuleSideInfo;

typedef struct {
    int main_data_begin;
    int private_bits;
    int scfsi[2][4];
    MP3GranuleSideInfo granule[2][2];
} MP3SideInfo;

/* Matches mp3_huffman.c */
typedef struct {
    uint8_t *buffer;
    uint32_t bit_offset;
    uint32_t size_in_bits;
} BitReader;

/* Shared module prototypes */
void bs_init(BitStream *bs, const uint8_t *data, int len);
int  mp3_find_sync(const uint8_t *buf, int len);
int  mp3_parse_header(const uint8_t *buf, MP3Header *hdr);
int  mp3_parse_side_info(BitStream *bs, const MP3Header *hdr, MP3SideInfo *si);

int  huffman_decode_granule(BitReader *br, GranuleInfo *gi, int32_t is[576]);
void dequantize_samples(const int32_t is[576], float xr[576], const GranuleInfo *gi);
/* Return the exclusive spectral bound AFTER short-window reordering. */
int dequantize_samples_q18(const int32_t is[576], int32_t xr_q18[576], const GranuleInfo *gi, int nz_end);

void mp3_synthesize_granule(float in[32][18], int16_t *pcm_out, int channels);
void mp3_synthesize_granule_bt(float in[32][18], int16_t *pcm_out, int channels, int block_type, int mixed_block_flag);
void mp3_synthesize_granule_bt_q18(const int32_t in_q18[32][18], int16_t *pcm_out, int channels, int block_type, int mixed_block_flag, int nz_end);

typedef struct {
    int sb, ch, center, bits, shared;
    const int8_t (*triplets)[4];
    uint32_t scale[2][3];
} MP2Band;

typedef struct {
    int32_t  overlap_q16[2][32][18];
    int16_t  V_delay[2][1024];
    int32_t  V_delay32[2][2048]; /* Double-mirrored 8 KB/ch ringbuffer for zero-wrap 68080 fused Dual-MAC window */
    int      V_pos[2];
    uint32_t ov_nonzero_mask[2];
    union {
        int16_t q12[2][36][32];
        int32_t mix_q16[2][36][32];
    } mp2;
    MP2Band bands[64];
    int      fast_ammx; /* 0 = HQ 32-bit MAC + 16-bit window (quality 2), 1 = fast AMMX (quality 0/1) */
} MP3SynthState;

void mp3_synth_init_tables_public(void);
void mp3_synthesize_granule_bt_q18_ctx(MP3SynthState *st, int ch, const int32_t in_q18[32][18],
                                       int16_t *pcm_ch_out, int block_type, int mixed_block_flag, int nz_end);
void mp3_synth_filterbank_18_ctx(MP3SynthState *st, int ch, int16_t samples_q12[18][32],
                                 int16_t *pcm_ch_out);
void mp3_synth_filterbank_18_hq_ctx(MP3SynthState *st, int ch, const int32_t samples_q16[18][32],
                                    int16_t *pcm_ch_out);

/* Layer II (MP2) decoder */
void mp2_init_triplets(void);
int mp2_decode_frame(const uint8_t *frame_buf, const MP3Header *hdr,
                     MP3SynthState *synth, int16_t *pcm_l, int16_t *pcm_r, int force_mono);

/* Returns 0 on success, -1 on failure */
int  arne_audio_init(int sample_rate, int channels);
void arne_audio_play_frame(const int16_t *pcm_samples, int num_samples);
void arne_audio_close(void);

#endif /* MP3_DEF_H */
