/*
 * mp3_reader.c - Pure ANSI C MP3 Bitstream and Frame Header Parser
 * 
 * Target Architecture/OS: Generic ANSI C / Apollo 68080 / AmigaOS compatible
 */

#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include "mp3_def.h"

/* --- Lookup Tables (MPEG-1/2 Layer II & Layer III) --- */

static const int bitrate_table_m1_l3[16] = {
    0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 0
};

static const int bitrate_table_m1_l2[16] = {
    0, 32, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 384, 0
};

static const int bitrate_table_m2_l2[16] = {
    0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160, 0
};

static const int samplerate_table_m1[4] = {
    44100, 48000, 32000, 0
};

/* --- Bitstream API --- */

/**
 * Initialize a BitStream structure.
 */
void bs_init(BitStream *bs, const uint8_t *data, int len) {
    bs->data = data;
    bs->len = len;
    bs->bit_pos = 0;
}

/**
 * Peeks up to 32 bits from the bitstream without advancing the bit position.
 */
uint32_t peek_bits(BitStream *bs, int n) {
    uint32_t res = 0;
    int bits_left = n;
    int curr_bit_pos = bs->bit_pos;

    if (n <= 0 || n > 32) return 0;

    while (bits_left > 0) {
        int byte_pos = curr_bit_pos >> 3;
        int bit_off = curr_bit_pos & 7;
        int bits_to_take;
        uint8_t mask, shift;
        uint32_t chunk;

        if (byte_pos >= bs->len) break;

        bits_to_take = 8 - bit_off;
        if (bits_to_take > bits_left) {
            bits_to_take = bits_left;
        }

        mask = (uint8_t)((1 << bits_to_take) - 1);
        shift = (uint8_t)(8 - bit_off - bits_to_take);
        chunk = (bs->data[byte_pos] >> shift) & mask;

        res = (res << bits_to_take) | chunk;
        bits_left -= bits_to_take;
        curr_bit_pos += bits_to_take;
    }
    return res;
}

/**
 * Advances the bit position by n bits.
 */
void skip_bits(BitStream *bs, int n) {
    bs->bit_pos += n;
}

/**
 * Reads up to 32 bits from the bitstream and advances bit position.
 */
uint32_t get_bits(BitStream *bs, int n) {
    uint32_t val = peek_bits(bs, n);
    skip_bits(bs, n);
    return val;
}

/* --- Frame Header & Bitstream Parsing --- */

/**
 * Searches for an 11 or 12-bit MP3 sync word (0xFFE or 0xFFF).
 * Returns byte offset of sync match or -1 if not found.
 */
int mp3_find_sync(const uint8_t *buf, int len) {
    int i;
    for (i = 0; i < len - 1; i++) {
        /* Sync check: 11 consecutive 1s (0xFF followed by byte starting with 111x xxxx) */
        if (buf[i] == 0xFF && (buf[i + 1] & 0xE0) == 0xE0) {
            return i;
        }
    }
    return -1;
}

/**
 * Parses an MPEG-1 Layer III frame header.
 * Returns 0 on success, -1 on failure/unsupported frame.
 */
int mp3_parse_header(const uint8_t *buf, MP3Header *hdr) {
    uint32_t h;

    h = ((uint32_t)buf[0] << 24) |
        ((uint32_t)buf[1] << 16) |
        ((uint32_t)buf[2] <<  8) |
        ((uint32_t)buf[3]);

    /* Check sync bits */
    if ((h & 0xFFE00000) != 0xFFE00000) {
        return -1;
    }

    /* MPEG Version: 11 = MPEG-1, 10 = MPEG-2 */
    int ver_bits = (int)((h >> 19) & 0x03);
    if (ver_bits == 3) {
        hdr->version = 1; /* MPEG-1 */
    } else if (ver_bits == 2) {
        hdr->version = 2; /* MPEG-2 LSF */
    } else {
        return -1;
    }

    /* Layer Description: 01 = Layer III, 10 = Layer II */
    int layer_bits = (int)((h >> 17) & 0x03);
    if (layer_bits == 1) {
        if (hdr->version != 1) return -1; /* Layer III currently MPEG-1 only */
        hdr->layer = 3;
    } else if (layer_bits == 2) {
        hdr->layer = 2;
    } else {
        return -1;
    }

    hdr->error_protection = (int)((h >> 16) & 0x01);
    hdr->bitrate_index   = (int)((h >> 12) & 0x0F);
    hdr->sample_rate_index = (int)((h >> 10) & 0x03);

    if (hdr->bitrate_index == 0x0F || hdr->bitrate_index == 0) return -1;
    if (hdr->sample_rate_index == 0x03) return -1;

    if (hdr->layer == 3) {
        hdr->bitrate_kbps = bitrate_table_m1_l3[hdr->bitrate_index];
    } else {
        hdr->bitrate_kbps = (hdr->version == 1)
            ? bitrate_table_m1_l2[hdr->bitrate_index]
            : bitrate_table_m2_l2[hdr->bitrate_index];
    }
    hdr->sample_rate  = samplerate_table_m1[hdr->sample_rate_index];
    if (hdr->version == 2) hdr->sample_rate >>= 1;

    hdr->padding          = (int)((h >> 9) & 0x01);
    hdr->private_bit      = (int)((h >> 8) & 0x01);
    hdr->channel_mode     = (int)((h >> 6) & 0x03);
    hdr->mode_extension   = (int)((h >> 4) & 0x03);
    hdr->copyright        = (int)((h >> 3) & 0x01);
    hdr->original         = (int)((h >> 2) & 0x01);
    hdr->emphasis         = (int)(h & 0x03);

    hdr->channels = (hdr->channel_mode == 3) ? 1 : 2;

    /* MPEG-1 Layer III frame size formula:
       FrameSize = 144 * Bitrate / SampleRate + Padding */
    hdr->frame_size = (144 * (hdr->bitrate_kbps * 1000) / hdr->sample_rate) + hdr->padding;

    /* Calculate side info size: Mono = 17 bytes, Stereo = 32 bytes */
    hdr->side_info_size = (hdr->channels == 1) ? 17 : 32;

    return 0;
}

/**
 * Extracts Side Information for MPEG-1 Layer III frame.
 * Returns 0 on success.
 */
int mp3_parse_side_info(BitStream *bs, const MP3Header *hdr, MP3SideInfo *si) {
    int ch, gr, band;
    const uint8_t *bp = bs->data;
    const uint8_t *bend = bs->data + bs->len;
    uint32_t bbuf = 0;
    int bcnt = 0;

#define FAST_BITS(n, dst) do { \
    while (bcnt < (n)) { bbuf = (bbuf << 8) | ((bp < bend) ? *bp++ : 0U); bcnt += 8; } \
    bcnt -= (n); \
    (dst) = (int)((bbuf >> bcnt) & ((1U << (n)) - 1U)); \
} while (0)

    /* Main data offset back-pointer (9 bits) */
    FAST_BITS(9, si->main_data_begin);

    /* Private bits */
    if (hdr->channels == 1) {
        FAST_BITS(5, si->private_bits);
    } else {
        FAST_BITS(3, si->private_bits);
    }

    /* Scalefactor Selection Information (scfsi) */
    for (ch = 0; ch < hdr->channels; ch++) {
        for (band = 0; band < 4; band++) {
            FAST_BITS(1, si->scfsi[ch][band]);
        }
    }

    /* Granule Information (MPEG-1 has 2 Granules) */
    for (gr = 0; gr < 2; gr++) {
        for (ch = 0; ch < hdr->channels; ch++) {
            MP3GranuleSideInfo *gi = &si->granule[gr][ch];

            FAST_BITS(12, gi->part2_3_length);
            FAST_BITS(9,  gi->big_values);
            FAST_BITS(8,  gi->global_gain);
            FAST_BITS(4,  gi->scalefac_compress);
            FAST_BITS(1,  gi->window_switching_flag);

            if (gi->window_switching_flag) {
                FAST_BITS(2, gi->block_type);
                FAST_BITS(1, gi->mixed_block_flag);
                FAST_BITS(5, gi->table_select[0]);
                FAST_BITS(5, gi->table_select[1]);
                gi->table_select[2]  = 0;
                FAST_BITS(3, gi->subblock_gain[0]);
                FAST_BITS(3, gi->subblock_gain[1]);
                FAST_BITS(3, gi->subblock_gain[2]);

                gi->region0_count = (gi->block_type == 2 && gi->mixed_block_flag == 0) ? 8 : 7;
                gi->region1_count = 0;
            } else {
                gi->block_type       = 0;
                gi->mixed_block_flag = 0;
                FAST_BITS(5, gi->table_select[0]);
                FAST_BITS(5, gi->table_select[1]);
                FAST_BITS(5, gi->table_select[2]);
                FAST_BITS(4, gi->region0_count);
                FAST_BITS(3, gi->region1_count);
                gi->subblock_gain[0] = 0;
                gi->subblock_gain[1] = 0;
                gi->subblock_gain[2] = 0;
            }

            FAST_BITS(1, gi->preflag);
            FAST_BITS(1, gi->scalefac_scale);
            FAST_BITS(1, gi->count1table_select);
        }
    }
#undef FAST_BITS

    return 0;
}

/* --- Example Verification Routine --- */

#ifndef MPEGA_LIBRARY_BUILD
int mp3_reader_standalone_main(void) {
    /* Sample synthetic MPEG-1 Layer III Frame Buffer (Header + Side Info mockup) */
    /* 0xFF, 0xFB, 0x90, 0x64 -> Sync, MPEG-1, Layer III, 128kbps, 44.1kHz, Padding=0, Joint Stereo */
    uint8_t dummy_frame[64] = {
        0xFF, 0xFB, 0x90, 0x64, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
    };

    MP3Header hdr;
    MP3SideInfo side_info;
    BitStream bs;
    int sync_idx;

    printf("=== MP3 Bitstream & Frame Parser ===\n");

    sync_idx = mp3_find_sync(dummy_frame, (int)sizeof(dummy_frame));
    if (sync_idx < 0) {
        printf("Error: Could not find MP3 sync pattern.\n");
        return 1;
    }
    printf("Found sync at byte offset: %d\n", sync_idx);

    if (mp3_parse_header(&dummy_frame[sync_idx], &hdr) != 0) {
        printf("Error: Invalid or unsupported MP3 header.\n");
        return 1;
    }

    printf("Header Information:\n");
    printf("  MPEG Version : MPEG-1\n");
    printf("  Layer        : Layer III\n");
    printf("  Bitrate      : %d kbps\n", hdr.bitrate_kbps);
    printf("  Sample Rate  : %d Hz\n", hdr.sample_rate);
    printf("  Channels     : %d\n", hdr.channels);
    printf("  Padding      : %d\n", hdr.padding);
    printf("  Frame Size   : %d bytes\n", hdr.frame_size);
    printf("  Side Info Size: %d bytes\n", hdr.side_info_size);

    /* Initialize bitstream starting after the 4-byte frame header */
    bs_init(&bs, &dummy_frame[sync_idx + 4], hdr.side_info_size);

    if (mp3_parse_side_info(&bs, &hdr, &side_info) == 0) {
        printf("\nSide Information Parsed Successfully:\n");
        printf("  Main Data Begin: %d\n", side_info.main_data_begin);
        printf("  Private Bits   : %d\n", side_info.private_bits);
        printf("  Granule 0, Ch 0 Part2_3 Length: %d\n", 
                side_info.granule[0][0].part2_3_length);
        printf("  Granule 0, Ch 0 Global Gain   : %d\n", 
                side_info.granule[0][0].global_gain);
    } else {
        printf("Error parsing side information.\n");
    }

    return 0;
}
#endif