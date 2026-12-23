#ifndef AC3_CONFIG_H
#define AC3_CONFIG_H

#define LIBA52_FIXED 1

#if defined(__m68k__) || defined(__BIG_ENDIAN__) || (defined(__BYTE_ORDER__) && __BYTE_ORDER__ == __ORDER_BIG_ENDIAN__)
#define WORDS_BIGENDIAN 1
#endif

#ifndef restrict
#define restrict __restrict__
#endif

#define RETSIGTYPE void

#endif /* AC3_CONFIG_H */
