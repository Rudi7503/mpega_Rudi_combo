#ifndef MP3_HUFFMAN_TABLES_H
#define MP3_HUFFMAN_TABLES_H

#include <stdint.h>
#include <stddef.h>

/*
 * Compact MP3 Layer III Huffman Lookup Entry
 * Each entry maps a codeword (hlen bits) to a pair (x, y) or quad (v, w, x, y).
 */
typedef struct {
    uint16_t code;   /* Left-aligned or canonical Huffman code bits */
    uint8_t  hlen;   /* Codeword bit length (0 = end of table) */
    uint8_t  x;      /* First decoded value (or packed v,w,x,y for quads) */
    uint8_t  y;      /* Second decoded value (unused for quads) */
} MP3HuffEntry;

typedef struct {
    const MP3HuffEntry *entries;
    uint16_t num_entries;
    uint8_t  linbits;
    uint8_t  is_quad; /* 1 for tables 32 and 33, 0 otherwise */
} MP3HuffTable;

/* Split across 3 small C files so Free-Tier LLMs never hit token limits */
extern const MP3HuffTable mp3_huff_t0_10[11];
extern const MP3HuffTable mp3_huff_t11_20[10];
extern const MP3HuffTable mp3_huff_t21_33[13];

/* Unified lookup helper (implemented in mp3_huffman.c) */
const MP3HuffTable *mp3_get_huffman_table(int table_idx);

/* Programmatically generated i^(4/3) table for dequantization */
extern const float mp3_pow43_tab[256];

#endif /* MP3_HUFFMAN_TABLES_H */
