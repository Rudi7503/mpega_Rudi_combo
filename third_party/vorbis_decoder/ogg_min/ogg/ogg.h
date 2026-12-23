#ifndef _OGG_H
#define _OGG_H

#include <ogg/os_types.h>

typedef struct {
    long endbyte;
    int  endbit;
    unsigned char *buffer;
    unsigned char *ptr;
    long storage;
} oggpack_buffer;

typedef struct {
    unsigned char *packet;
    long           bytes;
    long           b_o_s;
    long           e_o_s;
    ogg_int64_t    granulepos;
    ogg_int64_t    packetno;
} ogg_packet;

extern const unsigned long ogg_mask[33];

extern void oggpack_readinit(oggpack_buffer *b, unsigned char *buf, int bytes);

static __inline__ long oggpack_look(oggpack_buffer *b, int bits)
{
    unsigned long ret;
    unsigned long m;
    int eb;
    unsigned char *p;

    if ((unsigned)bits > 32U) return -1L;
    m = ogg_mask[bits];
    eb = b->endbit;
    bits += eb;

    if (b->endbyte >= b->storage - 4) {
        if (b->endbyte > b->storage - ((bits + 7) >> 3)) return -1L;
        if (bits == 0) return 0L;
    }

    p = b->ptr;
    ret = p[0] >> eb;
    if (bits > 8) {
        ret |= ((unsigned long)p[1]) << (8 - eb);
        if (bits > 16) {
            ret |= ((unsigned long)p[2]) << (16 - eb);
            if (bits > 24) {
                ret |= ((unsigned long)p[3]) << (24 - eb);
                if (bits > 32 && eb) {
                    ret |= ((unsigned long)p[4]) << (32 - eb);
                }
            }
        }
    }
    return (long)(m & ret);
}

static __inline__ void oggpack_adv(oggpack_buffer *b, int bits)
{
    int bytes;
    bits += b->endbit;
    if (b->endbyte > b->storage - ((bits + 7) >> 3)) {
        b->ptr     = (unsigned char *)0;
        b->endbyte = b->storage;
        b->endbit  = 1;
        return;
    }
    bytes      = bits >> 3;
    b->ptr     += bytes;
    b->endbyte += bytes;
    b->endbit   = bits & 7;
}

static __inline__ long oggpack_read(oggpack_buffer *b, int bits)
{
    long ret;
    unsigned long m;
    int eb, bytes;
    unsigned char *p;

    if ((unsigned)bits > 32U) goto overflow;
    m = ogg_mask[bits];
    eb = b->endbit;
    bits += eb;

    if (b->endbyte >= b->storage - 4) {
        if (b->endbyte > b->storage - ((bits + 7) >> 3)) goto overflow;
        if (bits == 0) return 0L;
    }

    p = b->ptr;
    ret = p[0] >> eb;
    if (bits > 8) {
        ret |= ((unsigned long)p[1]) << (8 - eb);
        if (bits > 16) {
            ret |= ((unsigned long)p[2]) << (16 - eb);
            if (bits > 24) {
                ret |= ((unsigned long)p[3]) << (24 - eb);
                if (bits > 32 && eb) {
                    ret |= ((unsigned long)p[4]) << (32 - eb);
                }
            }
        }
    }
    ret &= m;
    bytes      = bits >> 3;
    b->ptr     = p + bytes;
    b->endbyte += bytes;
    b->endbit   = bits & 7;
    return ret;

overflow:
    b->ptr     = (unsigned char *)0;
    b->endbyte = b->storage;
    b->endbit  = 1;
    return -1L;
}

static __inline__ long oggpack_bytes(oggpack_buffer *b)
{
    return b->endbyte + ((b->endbit + 7) >> 3);
}

#endif /* _OGG_H */
