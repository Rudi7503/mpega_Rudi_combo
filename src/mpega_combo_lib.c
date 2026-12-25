/*
 * mpega_combo_lib.c - Combined Drop-In AmigaOS mpega.library (68080)
 * Supports MP3, MP2, AAC (ADTS), Ogg-Opus, Ogg-Vorbis, and AC-3 with automatic header detection.
 */

#include <exec/types.h>
#include <exec/memory.h>
#include <exec/resident.h>
#include <exec/libraries.h>
#include <exec/execbase.h>
#include <dos/dos.h>
#include <utility/hooks.h>
#include <proto/exec.h>
#include <proto/dos.h>
#include <proto/utility.h>
#include <stdint.h>

#include "libraries/mpega.h"
#include "mp3_def.h"
#include "neaacdec.h"
#include "opus.h"
#include "ivorbiscodec.h"
#include "config.h"
#include "a52.h"

#define REG(reg, arg) arg __asm(#reg)

#define LIB_VERSION  2
#define LIB_REVISION 7
#define LIB_NAME     "mpega.library"
#define LIB_ID       "mpega 2.7 (23.12.26) [68080 MP3+MP2+AAC+Opus+Vorbis+AC3]\r\n"

struct PrivateBase {
    struct Library pv_Lib;
    BPTR           pv_SegList;
};

struct ExecBase   *SysBase = NULL;
struct DosLibrary *DOSBase = NULL;
struct Library    *UtilityBase = NULL;
extern struct Library *MathIeeeDoubBasBase;
extern struct Library *MathIeeeDoubTransBase;
extern struct Library *MathIeeeSingBasBase;

extern void *memcpy(void *dst, const void *src, size_t n);
extern void *memmove(void *dst, const void *src, size_t n);
extern void *memset(void *dst, int c, size_t n);
extern int   memcmp(const void *s1, const void *s2, size_t n);
extern void  mp3_ms_stereo_mac(int32_t *left_q18, int32_t *right_q18, int count);

#define IN_BUF_SIZE 16384
#define FMT_MP3  0
#define FMT_AAC  1
#define FMT_OPUS   2
#define FMT_AC3    3
#define FMT_VORBIS 4

typedef struct {
    MPEGA_STREAM  pub;
    int           fmt;
    struct Hook  *bs_access;
    APTR          bs_handle;
    BPTR          dos_fh;
    LONG          stream_size;
    LONG          file_pos;
    int           force_mono;
    int           scale_percent;
    ULONG         samples_played;

    uint8_t      *in_buf;
    int           in_buf_size;
    int           in_pos;
    int           in_len;
    int           eof;

    /* MP3 / MP2 state */
    uint8_t       frame_buf[2048];
    uint8_t       reservoir[8192 + 8];
    int           res_len;
    int           scalefac_l[2][23];
    int32_t       is_samples[576];
    int32_t       xr_q18[2][576];
    MP3SynthState synth;

    /* AAC state */
    NeAACDecHandle aac_dec;
    uint8_t        aac_frame[8192];
    int16_t        aac_pcm[4096 * 2];
    int            aac_ring_pos;
    int            aac_ring_len;
    int            aac_ring_ch;

    /* Ogg-Opus state */
    OpusDecoder  *opus_dec;
    uint16_t      opus_preskip;
    uint32_t      opus_skip_rem;
    LONG          opus_data_start;
    uint64_t      opus_total_granule;
    uint8_t       ogg_seg_tbl[255];
    int           ogg_seg_cnt;
    int           ogg_seg_idx;
    uint8_t       opus_pkt[16384];
    int16_t       opus_pcm[5760 * 2];
    int           opus_ring_pos;
    int           opus_ring_len;

    /* Ogg-Vorbis state (Tremor integer-only) */
    vorbis_info       vorbis_vi;
    vorbis_comment    vorbis_vc;
    vorbis_dsp_state  vorbis_vd;
    vorbis_block      vorbis_vb;
    int               vorbis_init;
    ogg_int64_t       vorbis_pktno;

    /* AC-3 state */
    a52_state_t  *ac3_dec;
    uint8_t       ac3_frame[4096];
    int           ac3_blk_idx;
} InternalStream;

/* ---- Forward declarations ---- */
struct Library *LibInit(REG(d0, struct PrivateBase *pb), REG(a0, BPTR seglist), REG(a6, struct ExecBase *sysbase));
struct Library *LIB_Open(REG(a6, struct PrivateBase *pb));
BPTR            LIB_Close(REG(a6, struct PrivateBase *pb));
BPTR            LIB_Expunge(REG(a6, struct PrivateBase *pb));
LONG            LIB_Reserved(void);

MPEGA_STREAM *LIB_MPEGA_open(REG(a6, struct PrivateBase *pb), REG(a0, char *stream_name), REG(a1, MPEGA_CTRL *ctrl));
void          LIB_MPEGA_close(REG(a6, struct PrivateBase *pb), REG(a0, MPEGA_STREAM *ms));
LONG          LIB_MPEGA_decode_frame(REG(a6, struct PrivateBase *pb), REG(a0, MPEGA_STREAM *ms), REG(a1, WORD *pcm[MPEGA_MAX_CHANNELS]));
LONG          LIB_MPEGA_seek(REG(a6, struct PrivateBase *pb), REG(a0, MPEGA_STREAM *ms), REG(d0, ULONG ms_time_position));
LONG          LIB_MPEGA_time(REG(a6, struct PrivateBase *pb), REG(a0, MPEGA_STREAM *ms), REG(a1, ULONG *ms_time_position));
LONG          LIB_MPEGA_find_sync(REG(a6, struct PrivateBase *pb), REG(a0, UBYTE *buffer), REG(d0, LONG buffer_size));
LONG          LIB_MPEGA_scale(REG(a6, struct PrivateBase *pb), REG(a0, MPEGA_STREAM *ms), REG(d0, LONG scale_percent));

LONG _start(void) { return -1; }

ULONG LibVectors[] = {
    (ULONG)&LIB_Open,
    (ULONG)&LIB_Close,
    (ULONG)&LIB_Expunge,
    (ULONG)&LIB_Reserved,
    (ULONG)&LIB_MPEGA_open,
    (ULONG)&LIB_MPEGA_close,
    (ULONG)&LIB_MPEGA_decode_frame,
    (ULONG)&LIB_MPEGA_seek,
    (ULONG)&LIB_MPEGA_time,
    (ULONG)&LIB_MPEGA_find_sync,
    (ULONG)&LIB_MPEGA_scale,
    0xFFFFFFFF
};

struct LibInitStruct {
    ULONG LibSize;
    void *FuncTable;
    void *DataTable;
    void (*InitFunc)(void);
};

struct LibInitStruct LibInitData = {
    sizeof(struct PrivateBase),
    LibVectors,
    NULL,
    (void (*)(void))&LibInit
};

static const char LibVersion[] = "$VER: " LIB_ID;

static const struct Resident RomTag __attribute__((__aligned__(2))) = {
    RTC_MATCHWORD,
    (struct Resident *)&RomTag,
    (APTR)(&RomTag + 1),
    RTF_AUTOINIT,
    LIB_VERSION,
    NT_LIBRARY,
    0,
    LIB_NAME,
    (char *)&LibVersion[6],
    &LibInitData
};

LONG LIB_Reserved(void) { return 0; }

static void LibCleanup(void)
{
    if (MathIeeeSingBasBase)   { CloseLibrary(MathIeeeSingBasBase); MathIeeeSingBasBase = NULL; }
    if (MathIeeeDoubBasBase)   { CloseLibrary(MathIeeeDoubBasBase); MathIeeeDoubBasBase = NULL; }
    if (MathIeeeDoubTransBase) { CloseLibrary(MathIeeeDoubTransBase); MathIeeeDoubTransBase = NULL; }
    if (UtilityBase) { CloseLibrary(UtilityBase); UtilityBase = NULL; }
    if (DOSBase)     { CloseLibrary((struct Library *)DOSBase); DOSBase = NULL; }
}

struct Library *LibInit(REG(d0, struct PrivateBase *pb), REG(a0, BPTR seglist), REG(a6, struct ExecBase *sysbase))
{
    SysBase = sysbase;
    DOSBase = (struct DosLibrary *)OpenLibrary("dos.library", 36);
    UtilityBase = OpenLibrary("utility.library", 36);
    MathIeeeDoubBasBase   = OpenLibrary("mathieeedoubbas.library", 34);
    MathIeeeDoubTransBase = OpenLibrary("mathieeedoubtrans.library", 34);
    MathIeeeSingBasBase   = OpenLibrary("mathieeesingbas.library", 34);
    if (DOSBase && UtilityBase) {
        pb->pv_Lib.lib_Revision = LIB_REVISION;
        pb->pv_SegList = seglist;
        mp3_synth_init_tables_public();
        mp2_init_triplets();
        return &pb->pv_Lib;
    }
    LibCleanup();
    FreeMem((APTR)((ULONG)pb - (ULONG)pb->pv_Lib.lib_NegSize),
            pb->pv_Lib.lib_NegSize + pb->pv_Lib.lib_PosSize);
    return NULL;
}

struct Library *LIB_Open(REG(a6, struct PrivateBase *pb))
{
    pb->pv_Lib.lib_Flags &= ~LIBF_DELEXP;
    pb->pv_Lib.lib_OpenCnt++;
    return &pb->pv_Lib;
}

BPTR LIB_Expunge(REG(a6, struct PrivateBase *pb))
{
    if (pb->pv_Lib.lib_OpenCnt == 0) {
        BPTR seglist = pb->pv_SegList;
        Remove(&pb->pv_Lib.lib_Node);
        LibCleanup();
        FreeMem((APTR)((ULONG)pb - (ULONG)pb->pv_Lib.lib_NegSize),
                pb->pv_Lib.lib_NegSize + pb->pv_Lib.lib_PosSize);
        return seglist;
    }
    pb->pv_Lib.lib_Flags |= LIBF_DELEXP;
    return 0L;
}

BPTR LIB_Close(REG(a6, struct PrivateBase *pb))
{
    if (pb->pv_Lib.lib_OpenCnt > 0) pb->pv_Lib.lib_OpenCnt--;
    if (pb->pv_Lib.lib_OpenCnt == 0 && (pb->pv_Lib.lib_Flags & LIBF_DELEXP)) {
        return LIB_Expunge(pb);
    }
    return 0L;
}

/* ---- Buffered I/O helpers ---- */
static LONG stream_read_raw(InternalStream *ist, void *buf, LONG bytes)
{
    if (ist->bs_access) {
        MPEGA_ACCESS acc;
        acc.func = MPEGA_BSFUNC_READ;
        acc.data.read.buffer = buf;
        acc.data.read.num_bytes = bytes;
        return (LONG)CallHookPkt(ist->bs_access, ist->bs_handle, &acc);
    }
    if (ist->dos_fh) {
        return Read(ist->dos_fh, buf, bytes);
    }
    return -1;
}

static LONG stream_seek_raw(InternalStream *ist, LONG pos)
{
    if (ist->bs_access) {
        MPEGA_ACCESS acc;
        acc.func = MPEGA_BSFUNC_SEEK;
        acc.data.seek.abs_byte_seek_pos = pos;
        return (LONG)CallHookPkt(ist->bs_access, ist->bs_handle, &acc);
    }
    if (ist->dos_fh) {
        LONG old = Seek(ist->dos_fh, pos, OFFSET_BEGINNING);
        return (old >= 0) ? 0 : -1;
    }
    return -1;
}

static int ensure_in_buf(InternalStream *ist, int needed)
{
    int avail = ist->in_len - ist->in_pos;
    if (avail >= needed) return 1;
    if (ist->eof) return 0;

    if (avail > 0 && ist->in_pos > 0) {
        memmove(ist->in_buf, ist->in_buf + ist->in_pos, (size_t)avail);
    }
    ist->in_pos = 0;
    ist->in_len = avail;

    while (ist->in_len < needed && ist->in_len < ist->in_buf_size) {
        LONG got = stream_read_raw(ist, ist->in_buf + ist->in_len, ist->in_buf_size - ist->in_len);
        if (got <= 0) {
            ist->eof = 1;
            break;
        }
        ist->in_len += (int)got;
        ist->file_pos += got;
    }
    return (ist->in_len - ist->in_pos) >= needed;
}

static void skip_id3v2(InternalStream *ist)
{
    if (!ensure_in_buf(ist, 10)) return;
    const uint8_t *p = ist->in_buf + ist->in_pos;
    if (p[0] == 'I' && p[1] == 'D' && p[2] == '3') {
        uint32_t sz = ((uint32_t)(p[6] & 0x7F) << 21) |
                      ((uint32_t)(p[7] & 0x7F) << 14) |
                      ((uint32_t)(p[8] & 0x7F) << 7)  |
                      (uint32_t)(p[9] & 0x7F);
        LONG total = 10 + (LONG)sz;
        int avail = ist->in_len - ist->in_pos;
        if (total <= avail) {
            ist->in_pos += (int)total;
        } else {
            LONG target = (ist->file_pos - avail) + total;
            ist->in_pos = 0;
            ist->in_len = 0;
            if (stream_seek_raw(ist, target) == 0) {
                ist->file_pos = target;
            }
        }
    }
}

static uint64_t read_le64(const uint8_t *p)
{
    uint32_t lo = (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
    uint32_t hi = (uint32_t)p[4] | ((uint32_t)p[5] << 8) | ((uint32_t)p[6] << 16) | ((uint32_t)p[7] << 24);
    return ((uint64_t)hi << 32) | (uint64_t)lo;
}

static int ogg_scan_page_from(InternalStream *ist, LONG pos, LONG *out_pos, uint64_t *out_g, int want_last)
{
    if (stream_seek_raw(ist, pos) != 0) return 0;
    ist->file_pos = pos;
    ist->in_pos = 0;
    ist->in_len = 0;
    ist->eof = 0;
    if (!ensure_in_buf(ist, 27)) return 0;
    int avail = ist->in_len;
    int found = 0;
    int i;
    for (i = 0; i + 27 <= avail; i++) {
        const uint8_t *h = ist->in_buf + i;
        if (h[0] == 'O' && h[1] == 'g' && h[2] == 'g' && h[3] == 'S' && h[4] == 0) {
            uint64_t g = read_le64(h + 6);
            if (g == 0xFFFFFFFFFFFFFFFFULL) continue;
            if (!want_last && (h[5] & 0x01) != 0) continue;
            *out_pos = pos + i;
            *out_g = g;
            found = 1;
            if (!want_last) return 1;
        }
    }
    return found;
}

static int ogg_next_packet_skip(InternalStream *ist, int *out_len)
{
    int pkt_len = 0;
    for (;;) {
        if (ist->ogg_seg_idx >= ist->ogg_seg_cnt) {
            if (!ensure_in_buf(ist, 27)) return 0;
            const uint8_t *h = ist->in_buf + ist->in_pos;
            if (h[0] != 'O' || h[1] != 'g' || h[2] != 'g' || h[3] != 'S') {
                return 0;
            }
            int nsegs = h[26];
            if (!ensure_in_buf(ist, 27 + nsegs)) return 0;
            h = ist->in_buf + ist->in_pos;
            memcpy(ist->ogg_seg_tbl, h + 27, (size_t)nsegs);
            ist->in_pos += 27 + nsegs;
            ist->ogg_seg_cnt = nsegs;
            ist->ogg_seg_idx = 0;
        }
        int seg = ist->ogg_seg_tbl[ist->ogg_seg_idx++];
        if (seg > 0) {
            if (!ensure_in_buf(ist, seg)) return 0;
            ist->in_pos += seg;
            pkt_len += seg;
        }
        if (seg < 255) {
            if (out_len) *out_len = pkt_len;
            return 1;
        }
    }
}

/* ---- Streaming Ogg-Opus / Ogg-Vorbis reader ---- */
static int ogg_next_packet(InternalStream *ist, uint8_t *out_pkt, int *out_len)
{
    int pkt_len = 0;
    for (;;) {
        if (ist->ogg_seg_idx >= ist->ogg_seg_cnt) {
            if (!ensure_in_buf(ist, 27)) return 0;
            const uint8_t *h = ist->in_buf + ist->in_pos;
            if (h[0] != 'O' || h[1] != 'g' || h[2] != 'g' || h[3] != 'S') {
                return 0;
            }
            int nsegs = h[26];
            if (!ensure_in_buf(ist, 27 + nsegs)) return 0;
            h = ist->in_buf + ist->in_pos;
            memcpy(ist->ogg_seg_tbl, h + 27, (size_t)nsegs);
            ist->in_pos += 27 + nsegs;
            ist->ogg_seg_cnt = nsegs;
            ist->ogg_seg_idx = 0;
        }
        int seg = ist->ogg_seg_tbl[ist->ogg_seg_idx++];
        if (seg > 0) {
            if (!ensure_in_buf(ist, seg)) return 0;
            if (pkt_len + seg <= (int)sizeof(ist->opus_pkt)) {
                memcpy(out_pkt + pkt_len, ist->in_buf + ist->in_pos, (size_t)seg);
                pkt_len += seg;
            }
            ist->in_pos += seg;
        }
        if (seg < 255) {
            *out_len = pkt_len;
            return 1;
        }
    }
}

/* ---- ADTS AAC frame reader ---- */
static int adts_parse_hdr(const uint8_t *p, int avail, int *out_fl)
{
    if (avail < 7) return 0;
    if (p[0] != 0xFF || (p[1] & 0xF6) != 0xF0) return 0;
    /* MPEG-4/2 layer field (bits 2..1 of byte 1) must be 00 for ADTS AAC */
    if ((p[1] & 0x06) != 0) return 0;
    int sr_idx = (p[2] >> 2) & 0x0F;
    if (sr_idx >= 13) return 0; /* reserved sampling frequency */
    int fl = ((int)(p[3] & 0x03) << 11) |
             ((int)p[4] << 3) |
             ((int)(p[5] >> 5) & 0x07);
    if (fl < 7 || fl > 8192) return 0;
    if (out_fl) *out_fl = fl;
    return 1;
}

static int adts_find_sync(const uint8_t *buf, int len)
{
    int i;
    for (i = 0; i + 7 <= len; i++) {
        int fl = 0;
        if (adts_parse_hdr(buf + i, len - i, &fl)) {
            /* If we have enough buffered data, confirm the next ADTS header too */
            if (i + fl + 7 <= len) {
                if (adts_parse_hdr(buf + i + fl, len - (i + fl), NULL)) return i;
            } else {
                return i;
            }
        }
    }
    return -1;
}

static const uint8_t *read_next_adts_frame(InternalStream *ist, int *out_len)
{
    for (;;) {
        if (!ensure_in_buf(ist, 7)) return NULL;
        int avail = ist->in_len - ist->in_pos;
        int off = adts_find_sync(ist->in_buf + ist->in_pos, avail);
        if (off < 0) {
            ist->in_pos = (avail > 6) ? (ist->in_len - 6) : ist->in_len;
            if (ist->eof) return NULL;
            continue;
        }
        ist->in_pos += off;
        if (!ensure_in_buf(ist, 7)) return NULL;
        const uint8_t *p = ist->in_buf + ist->in_pos;
        int fl = ((int)(p[3] & 0x03) << 11) | ((int)p[4] << 3) | ((int)(p[5] >> 5) & 0x07);
        if (fl < 7 || fl > (int)sizeof(ist->aac_frame)) {
            ist->in_pos++;
            continue;
        }
        if (!ensure_in_buf(ist, fl)) return NULL;
        p = ist->in_buf + ist->in_pos;
        memcpy(ist->aac_frame, p, (size_t)fl);
        ist->in_pos += fl;
        *out_len = fl;
        return ist->aac_frame;
    }
}

/* ---- MP3 / MP2 frame reader ---- */
static const uint8_t *read_next_frame_ptr(InternalStream *ist, MP3Header *hdr)
{
    int avail = ist->in_len - ist->in_pos;
    if (avail >= 4) {
        const uint8_t *p = ist->in_buf + ist->in_pos;
        if (p[0] == 0xFF && (p[1] & 0xE0) == 0xE0 &&
            mp3_parse_header(p, hdr) == 0 &&
            hdr->frame_size > 4 && hdr->frame_size <= (int)sizeof(ist->frame_buf)) {
            if (avail >= hdr->frame_size) {
                ist->in_pos += hdr->frame_size;
                return p;
            }
        }
    }
    for (;;) {
        if (!ensure_in_buf(ist, 4)) return NULL;
        avail = ist->in_len - ist->in_pos;
        int off = mp3_find_sync(ist->in_buf + ist->in_pos, avail);
        if (off < 0) {
            ist->in_pos = (avail > 3) ? (ist->in_len - 3) : ist->in_len;
            if (ist->eof) return NULL;
            continue;
        }
        ist->in_pos += off;
        if (!ensure_in_buf(ist, 4)) return NULL;
        if (mp3_parse_header(ist->in_buf + ist->in_pos, hdr) == 0 &&
            hdr->frame_size > 4 && hdr->frame_size <= (int)sizeof(ist->frame_buf)) {
            if (!ensure_in_buf(ist, hdr->frame_size)) return NULL;
            const uint8_t *p = ist->in_buf + ist->in_pos;
            ist->in_pos += hdr->frame_size;
            return p;
        }
        ist->in_pos++;
    }
}

static int read_next_frame(InternalStream *ist, MP3Header *hdr)
{
    const uint8_t *p = read_next_frame_ptr(ist, hdr);
    if (!p) return 0;
    memcpy(ist->frame_buf, p, (size_t)hdr->frame_size);
    return 1;
}

static void deinterleave_pcm(const int16_t *src, int n_per_ch, int src_ch, int dec_ch,
                           WORD *pcm[MPEGA_MAX_CHANNELS])
{
    int i;
    int16_t *l = (int16_t *)pcm[0];
    int16_t *r = (pcm[1]) ? (int16_t *)pcm[1] : l;
    if (src_ch == 1) {
        for (i = 0; i < n_per_ch; i++) {
            int16_t s = src[i];
            l[i] = s;
            if (dec_ch == 2 && pcm[1]) r[i] = s;
        }
    } else if (dec_ch == 1) {
        for (i = 0; i < n_per_ch; i++) {
            l[i] = (int16_t)(((int32_t)src[i * 2] + (int32_t)src[i * 2 + 1]) >> 1);
        }
    } else {
        for (i = 0; i < n_per_ch; i++) {
            l[i] = src[i * 2];
            r[i] = src[i * 2 + 1];
        }
    }
}

MPEGA_STREAM *LIB_MPEGA_open(REG(a6, struct PrivateBase *pb), REG(a0, char *stream_name), REG(a1, MPEGA_CTRL *ctrl))
{
    (void)pb;
    InternalStream *ist = (InternalStream *)AllocVec(sizeof(InternalStream), MEMF_ANY | MEMF_CLEAR);
    if (!ist) return NULL;
    ist->scale_percent = 100;

    int req_bs = (ctrl && ctrl->stream_buffer_size > 0) ? (int)ctrl->stream_buffer_size : IN_BUF_SIZE;
    if (req_bs < 4096) req_bs = 4096;
    if (req_bs > 1024 * 1024) req_bs = 1024 * 1024;
    ist->in_buf_size = req_bs;
    ist->in_buf = (uint8_t *)AllocVec((ULONG)ist->in_buf_size, MEMF_ANY);
    if (!ist->in_buf) { FreeVec(ist); return NULL; }

    if (ctrl && ctrl->bs_access) {
        MPEGA_ACCESS acc;
        acc.func = MPEGA_BSFUNC_OPEN;
        acc.data.open.stream_name = stream_name;
        acc.data.open.buffer_size = ist->in_buf_size;
        acc.data.open.stream_size = 0;
        ist->bs_access = ctrl->bs_access;
        ist->bs_handle = (APTR)CallHookPkt(ist->bs_access, NULL, &acc);
        if (!ist->bs_handle) { FreeVec(ist->in_buf); FreeVec(ist); return NULL; }
        ist->stream_size = acc.data.open.stream_size;
    } else {
        if (!stream_name) { FreeVec(ist->in_buf); FreeVec(ist); return NULL; }
        ist->dos_fh = Open((CONST_STRPTR)stream_name, MODE_OLDFILE);
        if (!ist->dos_fh) { FreeVec(ist->in_buf); FreeVec(ist); return NULL; }
        Seek(ist->dos_fh, 0, OFFSET_END);
        ist->stream_size = Seek(ist->dos_fh, 0, OFFSET_BEGINNING);
    }

    if (!ensure_in_buf(ist, 16)) {
        LIB_MPEGA_close(pb, &ist->pub);
        return NULL;
    }

    const uint8_t *p = ist->in_buf + ist->in_pos;

    /* 1. Check Ogg-Opus / Ogg-Vorbis ("OggS") */
    if (p[0] == 'O' && p[1] == 'g' && p[2] == 'g' && p[3] == 'S') {
        int pkt_len = 0;
        if (!ogg_next_packet(ist, ist->opus_pkt, &pkt_len)) {
            LIB_MPEGA_close(pb, &ist->pub);
            return NULL;
        }
        /* 1b. Ogg-Vorbis ("\x01vorbis") */
        if (pkt_len >= 7 && ist->opus_pkt[0] == 1 && memcmp(ist->opus_pkt + 1, "vorbis", 6) == 0) {
            ogg_packet op;
            vorbis_info_init(&ist->vorbis_vi);
            vorbis_comment_init(&ist->vorbis_vc);
            ist->vorbis_init = 1;
            ist->vorbis_pktno = 0;

            memset(&op, 0, sizeof(op));
            op.packet = ist->opus_pkt;
            op.bytes  = pkt_len;
            op.b_o_s  = 1;
            op.packetno = ist->vorbis_pktno++;
            if (vorbis_synthesis_headerin(&ist->vorbis_vi, &ist->vorbis_vc, &op) < 0) {
                LIB_MPEGA_close(pb, &ist->pub);
                return NULL;
            }
            /* Comment header (packet 1): skip arbitrarily large packets (e.g. embedded cover art) */
            if (!ogg_next_packet_skip(ist, NULL)) {
                LIB_MPEGA_close(pb, &ist->pub);
                return NULL;
            }
            {
                static const uint8_t empty_comment[16] = {
                    0x03, 'v','o','r','b','i','s',
                    0,0,0,0, /* vendor len = 0 */
                    0,0,0,0, /* comment count = 0 */
                    0x01     /* framing bit */
                };
                memset(&op, 0, sizeof(op));
                op.packet   = (unsigned char *)empty_comment;
                op.bytes    = sizeof(empty_comment);
                op.packetno = ist->vorbis_pktno++;
                if (vorbis_synthesis_headerin(&ist->vorbis_vi, &ist->vorbis_vc, &op) < 0) {
                    LIB_MPEGA_close(pb, &ist->pub);
                    return NULL;
                }
            }
            /* Setup header (packet 2) */
            if (!ogg_next_packet(ist, ist->opus_pkt, &pkt_len)) {
                LIB_MPEGA_close(pb, &ist->pub);
                return NULL;
            }
            memset(&op, 0, sizeof(op));
            op.packet   = ist->opus_pkt;
            op.bytes    = pkt_len;
            op.packetno = ist->vorbis_pktno++;
            if (vorbis_synthesis_headerin(&ist->vorbis_vi, &ist->vorbis_vc, &op) < 0) {
                LIB_MPEGA_close(pb, &ist->pub);
                return NULL;
            }
            if (vorbis_synthesis_init(&ist->vorbis_vd, &ist->vorbis_vi) != 0 ||
                vorbis_block_init(&ist->vorbis_vd, &ist->vorbis_vb) != 0) {
                LIB_MPEGA_close(pb, &ist->pub);
                return NULL;
            }
            ist->vorbis_init = 2;
            ist->opus_data_start = ist->file_pos - (ist->in_len - ist->in_pos);

            int vch = ist->vorbis_vi.channels;
            if (vch < 1) vch = 1;
            if (vch > 2) vch = 2;
            long vrate = ist->vorbis_vi.rate;
            if (vrate <= 0) vrate = 44100;
            long vbr = (ist->vorbis_vi.bitrate_nominal > 0) ? (ist->vorbis_vi.bitrate_nominal / 1000) : 128;

            ULONG v_ms_dur = (ist->stream_size > 0 && vbr > 0) ? (ULONG)((uint32_t)ist->stream_size * 8UL / (uint32_t)vbr) : 0UL;
            if (ist->stream_size > ist->opus_data_start + 64) {
                LONG tail_pos = ist->stream_size - 8192;
                if (tail_pos < ist->opus_data_start) tail_pos = ist->opus_data_start;
                LONG lp = 0;
                uint64_t lg = 0;
                if (ogg_scan_page_from(ist, tail_pos, &lp, &lg, 1) && lg > 0) {
                    ist->opus_total_granule = lg;
                    v_ms_dur = (ULONG)(lg * 1000ULL / (uint64_t)vrate);
                }
                stream_seek_raw(ist, ist->opus_data_start);
                ist->file_pos = ist->opus_data_start;
                ist->in_pos = 0;
                ist->in_len = 0;
                ist->eof = 0;
                ist->ogg_seg_cnt = 0;
                ist->ogg_seg_idx = 0;
            }

            ist->fmt               = FMT_VORBIS;
            ist->force_mono        = (ctrl && ctrl->layer_3.force_mono) ? 1 : 0;
            ist->pub.norm          = 1;
            ist->pub.layer         = 3;
            ist->pub.mode          = (vch == 1) ? MPEGA_MODE_MONO : MPEGA_MODE_STEREO;
            ist->pub.bitrate       = (WORD)vbr;
            ist->pub.frequency     = (LONG)vrate;
            ist->pub.channels      = (WORD)vch;
            ist->pub.ms_duration   = v_ms_dur;
            ist->pub.dec_channels  = (ist->force_mono || vch == 1) ? 1 : 2;
            ist->pub.dec_quality   = 2;
            ist->pub.dec_frequency = (LONG)vrate;
            ist->pub.handle        = ist;
            return &ist->pub;
        }
        /* 1a. Ogg-Opus ("OpusHead") */
        if (pkt_len < 19 || memcmp(ist->opus_pkt, "OpusHead", 8) != 0) {
            LIB_MPEGA_close(pb, &ist->pub);
            return NULL;
        }
        int ch = ist->opus_pkt[9];
        if (ch < 1 || ch > 2) ch = 2;
        ist->opus_preskip = (uint16_t)ist->opus_pkt[10] | ((uint16_t)ist->opus_pkt[11] << 8);
        ist->opus_skip_rem = ist->opus_preskip;

        /* Consume OpusTags packet (skip arbitrarily large packets safely) */
        if (!ogg_next_packet_skip(ist, NULL)) {
            LIB_MPEGA_close(pb, &ist->pub);
            return NULL;
        }
        ist->opus_data_start = ist->file_pos - (ist->in_len - ist->in_pos);

        int err = 0;
        ist->opus_dec = opus_decoder_create(48000, 2, &err);
        if (!ist->opus_dec || err != OPUS_OK) {
            LIB_MPEGA_close(pb, &ist->pub);
            return NULL;
        }

        ULONG opus_ms_dur = (ist->stream_size > 0) ? (ULONG)((uint32_t)ist->stream_size * 8UL / 128UL) : 0UL;
        if (ist->stream_size > ist->opus_data_start + 64) {
            LONG tail_pos = ist->stream_size - 8192;
            if (tail_pos < ist->opus_data_start) tail_pos = ist->opus_data_start;
            LONG lp = 0;
            uint64_t lg = 0;
            if (ogg_scan_page_from(ist, tail_pos, &lp, &lg, 1) && lg > ist->opus_preskip) {
                ist->opus_total_granule = lg;
                opus_ms_dur = (ULONG)((lg - (uint64_t)ist->opus_preskip) / 48ULL);
            }
            stream_seek_raw(ist, ist->opus_data_start);
            ist->file_pos = ist->opus_data_start;
            ist->in_pos = 0;
            ist->in_len = 0;
            ist->eof = 0;
            ist->ogg_seg_cnt = 0;
            ist->ogg_seg_idx = 0;
        }

        ist->fmt               = FMT_OPUS;
        ist->force_mono        = (ctrl && ctrl->layer_3.force_mono) ? 1 : 0;
        ist->pub.norm          = 1;
        ist->pub.layer         = 3;
        ist->pub.mode          = (ch == 1) ? MPEGA_MODE_MONO : MPEGA_MODE_STEREO;
        ist->pub.bitrate       = 128;
        ist->pub.frequency     = 48000;
        ist->pub.channels      = (WORD)ch;
        ist->pub.ms_duration   = opus_ms_dur;
        ist->pub.dec_channels  = (ist->force_mono || ch == 1) ? 1 : 2;
        ist->pub.dec_quality   = 2;
        ist->pub.dec_frequency = 48000;
        ist->pub.handle        = ist;
        return &ist->pub;
    }

    /* 1b. Check AC-3 (0x0B 0x77 syncframe) */
    if (p[0] == 0x0B && p[1] == 0x77) {
        int a_flags = 0, a_sr = 0, a_br = 0;
        int a_len = a52_syncinfo((uint8_t *)p, &a_flags, &a_sr, &a_br);
        if (a_len > 0 && a_sr > 0 && a_br > 0) {
            ist->ac3_dec = a52_init();
            if (!ist->ac3_dec) {
                LIB_MPEGA_close(pb, &ist->pub);
                return NULL;
            }
            static const int ac3_ch_tbl[11] = {2, 1, 2, 3, 3, 4, 4, 5, 1, 1, 2};
            int acmod = a_flags & A52_CHANNEL_MASK;
            int ch = (acmod < 11) ? ac3_ch_tbl[acmod] : 2;
            if (a_flags & A52_LFE) ch++;
            ist->fmt               = FMT_AC3;
            ist->ac3_blk_idx       = 6; /* load frame 0 on first decode_frame */
            ist->force_mono        = (ctrl && ctrl->layer_3.force_mono) ? 1 : 0;
            ist->pub.norm          = 1;
            ist->pub.layer         = 3;
            ist->pub.mode          = (ch == 1) ? MPEGA_MODE_MONO : MPEGA_MODE_STEREO;
            ist->pub.bitrate       = (WORD)(a_br / 1000);
            ist->pub.frequency     = (LONG)a_sr;
            ist->pub.channels      = (WORD)ch;
            ist->pub.ms_duration   = (ist->stream_size > 0)
                                     ? (ULONG)((uint64_t)(uint32_t)ist->stream_size * 8000ULL / (uint64_t)(uint32_t)a_br)
                                     : 0UL;
            ist->pub.dec_channels  = (ist->force_mono || ch == 1) ? 1 : 2;
            ist->pub.dec_quality   = 2;
            ist->pub.dec_frequency = (LONG)a_sr;
            ist->pub.handle        = ist;
            return &ist->pub;
        }
    }

    /* 2. Skip ID3v2 if present, then distinguish ADTS AAC vs MP3/MP2 reliably */
    skip_id3v2(ist);
    if (!ensure_in_buf(ist, 7)) {
        LIB_MPEGA_close(pb, &ist->pub);
        return NULL;
    }
    /* Read more data up front (when available) so we can verify two consecutive frame headers */
    (void)ensure_in_buf(ist, 4096);
    p = ist->in_buf + ist->in_pos;
    int det_avail = ist->in_len - ist->in_pos;

    int is_aac = 0;
    MP3Header probe_hdr;
    int mp3_ok_at_0 = (det_avail >= 4 && mp3_parse_header(p, &probe_hdr) == 0 &&
                       probe_hdr.frame_size > 4 && probe_hdr.frame_size <= (int)sizeof(ist->frame_buf));
    if (mp3_ok_at_0 && det_avail >= probe_hdr.frame_size + 4) {
        MP3Header next_hdr;
        mp3_ok_at_0 = (mp3_parse_header(p + probe_hdr.frame_size, &next_hdr) == 0 &&
                       next_hdr.layer == probe_hdr.layer &&
                       next_hdr.sample_rate == probe_hdr.sample_rate);
    }

    int adts_fl = 0;
    int adts_ok_at_0 = adts_parse_hdr(p, det_avail, &adts_fl);
    if (adts_ok_at_0 && det_avail >= adts_fl + 7) {
        adts_ok_at_0 = adts_parse_hdr(p + adts_fl, det_avail - adts_fl, NULL);
    }

    if (adts_ok_at_0 && !mp3_ok_at_0) {
        is_aac = 1;
    } else if (!adts_ok_at_0 && !mp3_ok_at_0) {
        int aac_off = adts_find_sync(p, det_avail);
        int mp3_off = mp3_find_sync(p, det_avail);
        if (aac_off >= 0 && (mp3_off < 0 || aac_off < mp3_off)) {
            is_aac = 1;
        }
    }

    if (is_aac) {
        int fl = 0;
        int saved_pos = ist->in_pos;
        const uint8_t *fptr = read_next_adts_frame(ist, &fl);
        if (!fptr) {
            LIB_MPEGA_close(pb, &ist->pub);
            return NULL;
        }
        ist->aac_dec = NeAACDecOpen();
        if (!ist->aac_dec) {
            LIB_MPEGA_close(pb, &ist->pub);
            return NULL;
        }
        NeAACDecConfigurationPtr cfg = NeAACDecGetCurrentConfiguration(ist->aac_dec);
        cfg->outputFormat = FAAD_FMT_16BIT;
        cfg->downMatrix = 0;
        NeAACDecSetConfiguration(ist->aac_dec, cfg);

        unsigned long sr = 44100;
        unsigned char ch = 2;
        if (NeAACDecInit(ist->aac_dec, (unsigned char *)fptr, (unsigned long)fl, &sr, &ch) < 0) {
            LIB_MPEGA_close(pb, &ist->pub);
            return NULL;
        }
        /* Rewind to decode frame 0 on first decode_frame call */
        ist->in_pos -= fl;
        if (ist->in_pos < 0) ist->in_pos = saved_pos;

        int kbps = (sr > 0) ? (int)((uint32_t)fl * (uint32_t)sr / 128000UL) : 128;
        if (kbps <= 0) kbps = 128;
        ist->fmt               = FMT_AAC;
        ist->force_mono        = (ctrl && ctrl->layer_3.force_mono) ? 1 : 0;
        ist->pub.norm          = 1;
        ist->pub.layer         = 3;
        ist->pub.mode          = (ch == 1) ? MPEGA_MODE_MONO : MPEGA_MODE_STEREO;
        ist->pub.bitrate       = (WORD)kbps;
        ist->pub.frequency     = (LONG)sr;
        ist->pub.channels      = (WORD)ch;
        ist->pub.ms_duration   = (ist->stream_size > 0) ? (ULONG)((uint32_t)ist->stream_size * 8UL / (uint32_t)kbps) : 0UL;
        ist->pub.dec_channels  = (ist->force_mono || ch == 1) ? 1 : 2;
        ist->pub.dec_quality   = 2;
        ist->pub.dec_frequency = (LONG)sr;
        ist->pub.handle        = ist;
        return &ist->pub;
    }

    /* 3. MP3 / MP2 */
    MP3Header hdr;
    int saved_pos = ist->in_pos;
    if (!read_next_frame(ist, &hdr)) {
        LIB_MPEGA_close(pb, &ist->pub);
        return NULL;
    }
    ist->in_pos -= hdr.frame_size;
    if (ist->in_pos < 0) ist->in_pos = saved_pos;

    ist->fmt = FMT_MP3;
    ist->force_mono = (ctrl)
        ? ((hdr.layer == 2 ? ctrl->layer_1_2.force_mono : ctrl->layer_3.force_mono) ? 1 : 0)
        : 0;

    ist->pub.norm          = (hdr.version == 1) ? 1 : 2;
    ist->pub.layer         = (WORD)hdr.layer;
    ist->pub.mode          = (WORD)hdr.channel_mode;
    ist->pub.bitrate       = (WORD)hdr.bitrate_kbps;
    ist->pub.frequency     = (LONG)hdr.sample_rate;
    ist->pub.channels      = (WORD)hdr.channels;
    ist->pub.ms_duration   = (hdr.bitrate_kbps > 0 && ist->stream_size > 0)
                             ? (ULONG)((uint32_t)ist->stream_size * 8UL / (uint32_t)hdr.bitrate_kbps)
                             : 0UL;
    ist->pub.dec_channels  = (ist->force_mono || hdr.channels == 1) ? 1 : 2;
    {
        WORD req_q = 2;
        if (ctrl) {
            if (hdr.layer == 2) {
                req_q = (ist->pub.dec_channels == 1)
                    ? ctrl->layer_1_2.mono.quality
                    : ctrl->layer_1_2.stereo.quality;
            } else if (hdr.layer == 3) {
                req_q = (ist->pub.dec_channels == 1)
                    ? ctrl->layer_3.mono.quality
                    : ctrl->layer_3.stereo.quality;
            }
        }
        if (req_q <= 1 && (hdr.layer == 2 || hdr.layer == 3)) {
            ist->synth.fast_ammx = 1;
            ist->pub.dec_quality = (req_q < 0) ? 0 : req_q;
        } else {
            ist->synth.fast_ammx = 0;
            ist->pub.dec_quality = 2;
        }
    }
    ist->pub.dec_frequency = (LONG)hdr.sample_rate;
    ist->pub.handle        = ist;
    return &ist->pub;
}

void LIB_MPEGA_close(REG(a6, struct PrivateBase *pb), REG(a0, MPEGA_STREAM *ms))
{
    (void)pb;
    if (!ms) return;
    InternalStream *ist = (InternalStream *)ms;
    if (ist->vorbis_init == 2) {
        vorbis_block_clear(&ist->vorbis_vb);
        vorbis_dsp_clear(&ist->vorbis_vd);
    }
    if (ist->vorbis_init >= 1) {
        vorbis_comment_clear(&ist->vorbis_vc);
        vorbis_info_clear(&ist->vorbis_vi);
        ist->vorbis_init = 0;
    }
    if (ist->ac3_dec)  { a52_free(ist->ac3_dec); ist->ac3_dec = NULL; }
    if (ist->opus_dec) { opus_decoder_destroy(ist->opus_dec); ist->opus_dec = NULL; }
    if (ist->aac_dec)  { NeAACDecClose(ist->aac_dec); ist->aac_dec = NULL; }
    if (ist->bs_access && ist->bs_handle) {
        MPEGA_ACCESS acc;
        acc.func = MPEGA_BSFUNC_CLOSE;
        CallHookPkt(ist->bs_access, ist->bs_handle, &acc);
        ist->bs_handle = NULL;
    }
    if (ist->dos_fh) {
        Close(ist->dos_fh);
        ist->dos_fh = 0;
    }
    if (ist->in_buf) {
        FreeVec(ist->in_buf);
        ist->in_buf = NULL;
    }
    FreeVec(ist);
}

LONG LIB_MPEGA_decode_frame(REG(a6, struct PrivateBase *pb), REG(a0, MPEGA_STREAM *ms), REG(a1, WORD *pcm[MPEGA_MAX_CHANNELS]))
{
    (void)pb;
    if (!ms || !pcm || !pcm[0]) return MPEGA_ERR_BADVALUE;
    /* Apollo 68080: set SR bit 11 (AMMX context flag) so Exec saves/restores
       AMMX registers e0-e23 across task switches and never clobbers them. */
    __asm__ volatile(".word 0x007C,0x0800" ::: "cc"); /* ori.w #$0800,sr */
    InternalStream *ist = (InternalStream *)ms;

    if (ist->fmt == FMT_AC3) {
        if (ist->ac3_blk_idx >= 6) {
            int found = 0;
            while (ensure_in_buf(ist, 7)) {
                const uint8_t *ap = ist->in_buf + ist->in_pos;
                if (ap[0] == 0x0B && ap[1] == 0x77) {
                    int a_flags = 0, a_sr = 0, a_br = 0;
                    int a_len = a52_syncinfo((uint8_t *)ap, &a_flags, &a_sr, &a_br);
                    if (a_len > 0 && a_len <= (int)sizeof(ist->ac3_frame)) {
                        if (!ensure_in_buf(ist, a_len)) return MPEGA_ERR_EOF;
                        memcpy(ist->ac3_frame, ist->in_buf + ist->in_pos, (size_t)a_len);
                        ist->in_pos += a_len;
                        int out_flags = A52_STEREO | A52_ADJUST_LEVEL;
                        level_t lvl = (level_t)(1 << 26);
                        if (a52_frame(ist->ac3_dec, ist->ac3_frame, &out_flags, &lvl, 0) == 0) {
                            a52_dynrng(ist->ac3_dec, NULL, NULL);
                            ist->ac3_blk_idx = 0;
                            found = 1;
                            break;
                        }
                        continue;
                    }
                }
                ist->in_pos++;
            }
            if (!found) return MPEGA_ERR_EOF;
        }
        sample_t *samps = a52_samples(ist->ac3_dec);
        WORD *out_l = pcm[0];
        WORD *out_r = (ist->pub.dec_channels > 1 && pcm[1]) ? pcm[1] : NULL;
        int out_n = 0;
        int b;
        for (b = 0; b < 3 && ist->ac3_blk_idx < 6; b++, ist->ac3_blk_idx++) {
            if (a52_block(ist->ac3_dec) != 0) {
                ist->ac3_blk_idx = 6;
                break;
            }
            int k;
            if (out_r) {
                for (k = 0; k < 256; k++) {
                    int32_t vl = samps[k] >> 15;
                    int32_t vr = samps[256 + k] >> 15;
                    if (vl > 32767) vl = 32767; else if (vl < -32768) vl = -32768;
                    if (vr > 32767) vr = 32767; else if (vr < -32768) vr = -32768;
                    out_l[out_n + k] = (WORD)vl;
                    out_r[out_n + k] = (WORD)vr;
                }
            } else {
                for (k = 0; k < 256; k++) {
                    int32_t vm = ((samps[k] >> 15) + (samps[256 + k] >> 15)) >> 1;
                    if (vm > 32767) vm = 32767; else if (vm < -32768) vm = -32768;
                    out_l[out_n + k] = (WORD)vm;
                }
            }
            out_n += 256;
        }
        ist->samples_played += (ULONG)out_n;
        return (out_n > 0) ? (LONG)out_n : MPEGA_ERR_EOF;
    }

    if (ist->fmt == FMT_VORBIS) {
        ogg_int32_t **vpcm = NULL;
        int avail;
        while ((avail = vorbis_synthesis_pcmout(&ist->vorbis_vd, &vpcm)) <= 0) {
            int pkt_len = 0;
            if (!ogg_next_packet(ist, ist->opus_pkt, &pkt_len)) return MPEGA_ERR_EOF;
            if (pkt_len <= 0) continue;
            ogg_packet op;
            memset(&op, 0, sizeof(op));
            op.packet   = ist->opus_pkt;
            op.bytes    = pkt_len;
            op.packetno = ist->vorbis_pktno++;
            if (vorbis_synthesis(&ist->vorbis_vb, &op) == 0) {
                vorbis_synthesis_blockin(&ist->vorbis_vd, &ist->vorbis_vb);
            }
        }
        int out_n = (avail > MPEGA_PCM_SIZE) ? MPEGA_PCM_SIZE : avail;
        int vch = ist->vorbis_vi.channels;
        WORD *out_l = pcm[0];
        WORD *out_r = (ist->pub.dec_channels > 1 && pcm[1]) ? pcm[1] : NULL;
        if (out_r && vch >= 2) {
            extern void vorbis_pcm_stereo_asm(const ogg_int32_t *sl, const ogg_int32_t *sr,
                                              WORD *out_l, WORD *out_r, int count);
            vorbis_pcm_stereo_asm(vpcm[0], vpcm[1], out_l, out_r, out_n);
        } else if (vch >= 2) {
            ogg_int32_t *sl = vpcm[0];
            ogg_int32_t *sr = vpcm[1];
            for (int k = 0; k < out_n; k++) {
                ogg_int32_t vm = ((sl[k] >> 9) + (sr[k] >> 9)) >> 1;
                if (vm > 32767) vm = 32767; else if (vm < -32768) vm = -32768;
                out_l[k] = (WORD)vm;
            }
        } else {
            ogg_int32_t *sl = vpcm[0];
            for (int k = 0; k < out_n; k++) {
                ogg_int32_t vl = sl[k] >> 9;
                if (vl > 32767) vl = 32767; else if (vl < -32768) vl = -32768;
                out_l[k] = (WORD)vl;
            }
        }
        vorbis_synthesis_read(&ist->vorbis_vd, out_n);
        ist->samples_played += (ULONG)out_n;
        return (LONG)out_n;
    }

    if (ist->fmt == FMT_OPUS) {
        while (ist->opus_ring_pos >= ist->opus_ring_len) {
            int pkt_len = 0;
            if (!ogg_next_packet(ist, ist->opus_pkt, &pkt_len)) return MPEGA_ERR_EOF;
            int n = opus_decode(ist->opus_dec, ist->opus_pkt, (opus_int32)pkt_len, ist->opus_pcm, 5760, 0);
            if (n <= 0) continue;
            int start = 0;
            if (ist->opus_skip_rem > 0) {
                if ((uint32_t)n <= ist->opus_skip_rem) {
                    ist->opus_skip_rem -= (uint32_t)n;
                    continue;
                }
                start = (int)ist->opus_skip_rem;
                ist->opus_skip_rem = 0;
            }
            ist->opus_ring_pos = start;
            ist->opus_ring_len = n;
        }
        int avail = ist->opus_ring_len - ist->opus_ring_pos;
        int out_n = (avail > MPEGA_PCM_SIZE) ? MPEGA_PCM_SIZE : avail;
        deinterleave_pcm(ist->opus_pcm + ist->opus_ring_pos * 2, out_n, 2, ist->pub.dec_channels, pcm);
        ist->opus_ring_pos += out_n;
        ist->samples_played += (ULONG)out_n;
        return (LONG)out_n;
    }

    if (ist->fmt == FMT_AAC) {
        while (ist->aac_ring_pos >= ist->aac_ring_len) {
            int fl = 0;
            const uint8_t *fptr = read_next_adts_frame(ist, &fl);
            if (!fptr) return MPEGA_ERR_EOF;
            NeAACDecFrameInfo fi;
            int16_t *out = (int16_t *)NeAACDecDecode(ist->aac_dec, &fi, (unsigned char *)fptr, (unsigned long)fl);
            if (fi.error == 0 && fi.samples > 0 && out) {
                int ch = fi.channels ? fi.channels : 2;
                int n_per_ch = (int)(fi.samples / ch);
                if (n_per_ch <= 0) continue;
                if (n_per_ch > 4096) n_per_ch = 4096;
                int copy_ch = (ch > 2) ? 2 : ch;
                if (ch <= 2) {
                    memcpy(ist->aac_pcm, out, (size_t)(n_per_ch * ch) * sizeof(int16_t));
                } else {
                    for (int k = 0; k < n_per_ch; k++) {
                        ist->aac_pcm[k * 2]     = out[k * ch];
                        ist->aac_pcm[k * 2 + 1] = out[k * ch + 1];
                    }
                }
                ist->aac_ring_pos = 0;
                ist->aac_ring_len = n_per_ch;
                ist->aac_ring_ch  = copy_ch;
                break;
            }
        }
        int avail = ist->aac_ring_len - ist->aac_ring_pos;
        int out_n = (avail > MPEGA_PCM_SIZE) ? MPEGA_PCM_SIZE : avail;
        deinterleave_pcm(ist->aac_pcm + ist->aac_ring_pos * ist->aac_ring_ch,
                         out_n, ist->aac_ring_ch, ist->pub.dec_channels, pcm);
        ist->aac_ring_pos += out_n;
        ist->samples_played += (ULONG)out_n;
        return (LONG)out_n;
    }

    /* FMT_MP3 / MP2 */
    MP3Header hdr;
    const uint8_t *fptr = read_next_frame_ptr(ist, &hdr);
    if (!fptr) return MPEGA_ERR_EOF;

    if (hdr.layer == 2) {
        LONG out_n = (LONG)mp2_decode_frame(fptr, &hdr, &ist->synth,
                                            (int16_t *)pcm[0],
                                            (pcm[1] ? (int16_t *)pcm[1] : (int16_t *)pcm[0]),
                                            ist->force_mono);
        ist->samples_played += (ULONG)out_n;
        return out_n;
    }

    int hdr_off = 4 + (hdr.error_protection == 0 ? 2 : 0);
    BitStream bs;
    MP3SideInfo side_info;
    bs_init(&bs, fptr + hdr_off, hdr.frame_size - hdr_off);
    mp3_parse_side_info(&bs, &hdr, &side_info);

    int main_len = hdr.frame_size - hdr_off - hdr.side_info_size;
    const uint8_t *main_ptr = fptr + hdr_off + hdr.side_info_size;
    int mdb = side_info.main_data_begin;
    BitReader br;

    if (main_len < 0) main_len = 0;
    if (mdb <= ist->res_len && mdb + main_len <= 4096) {
        if (ist->res_len + main_len > 8192) {
            if (mdb > 0) {
                memmove(ist->reservoir, ist->reservoir + ist->res_len - mdb, (size_t)mdb);
            }
            ist->res_len = mdb;
        }
        int start_off = ist->res_len - mdb;
        memcpy(ist->reservoir + ist->res_len, main_ptr, (size_t)main_len);
        ist->res_len += main_len;
        br.buffer = ist->reservoir + start_off;
        br.bit_offset = 0;
        br.size_in_bits = (uint32_t)((mdb + main_len) * 8);
    } else {
        /* Keep appending into the bit reservoir so mid-stream joins with mdb > main_len recover! */
        if (main_len <= 4096) {
            int keep = (ist->res_len > 4096) ? 4096 : ist->res_len;
            if (keep > 0 && ist->res_len + main_len > 8192) {
                memmove(ist->reservoir, ist->reservoir + ist->res_len - keep, (size_t)keep);
                ist->res_len = keep;
            }
            memcpy(ist->reservoir + ist->res_len, main_ptr, (size_t)main_len);
            ist->res_len += main_len;
        } else {
            ist->res_len = 0;
        }
        /* Skip this underflowed granule cleanly (decode zero bits -> silence instead of garbage) */
        br.buffer = (uint8_t *)main_ptr;
        br.bit_offset = 0;
        br.size_in_bits = 0;
    }

    for (int gr = 0; gr < 2; gr++) {
        int nz_end_ch[2] = {576, 576};
        for (int ch = 0; ch < hdr.channels; ch++) {
            MP3GranuleSideInfo *gsi = &side_info.granule[gr][ch];
            GranuleInfo gi;
            gi.part2_3_length        = gsi->part2_3_length;
            gi.big_values            = gsi->big_values;
            gi.global_gain           = gsi->global_gain;
            gi.scalefac_compress     = gsi->scalefac_compress;
            gi.window_switching_flag = gsi->window_switching_flag;
            gi.block_type            = gsi->block_type;
            gi.mixed_block_flag      = gsi->mixed_block_flag;
            gi.table_select[0]       = gsi->table_select[0];
            gi.table_select[1]       = gsi->table_select[1];
            gi.table_select[2]       = gsi->table_select[2];
            gi.subblock_gain[0]      = gsi->subblock_gain[0];
            gi.subblock_gain[1]      = gsi->subblock_gain[1];
            gi.subblock_gain[2]      = gsi->subblock_gain[2];
            gi.region0_count         = gsi->region0_count;
            gi.region1_count         = gsi->region1_count;
            gi.preflag               = gsi->preflag;
            gi.scalefac_scale        = gsi->scalefac_scale;
            gi.count1table_select    = gsi->count1table_select;
            gi.sample_rate_idx       = hdr.sample_rate_index;
            gi.granule_idx           = gr;
            gi.scfsi_band[0]         = side_info.scfsi[ch][0];
            gi.scfsi_band[1]         = side_info.scfsi[ch][1];
            gi.scfsi_band[2]         = side_info.scfsi[ch][2];
            gi.scfsi_band[3]         = side_info.scfsi[ch][3];
            int has_scfsi = side_info.scfsi[ch][0] | side_info.scfsi[ch][1] |
                            side_info.scfsi[ch][2] | side_info.scfsi[ch][3];
            if (gr == 1 && has_scfsi) {
                memcpy(gi.scalefac_l, ist->scalefac_l[ch], sizeof(gi.scalefac_l));
            }
            nz_end_ch[ch] = huffman_decode_granule(&br, &gi, ist->is_samples);
            if (gr == 0 && has_scfsi) {
                memcpy(ist->scalefac_l[ch], gi.scalefac_l, sizeof(gi.scalefac_l));
            }
            nz_end_ch[ch] = dequantize_samples_q18(ist->is_samples, ist->xr_q18[ch], &gi, nz_end_ch[ch]);
        }

        if (hdr.channels == 2 && hdr.channel_mode == 1 && (hdr.mode_extension & 2)) {
            int max_nz = (nz_end_ch[0] > nz_end_ch[1]) ? nz_end_ch[0] : nz_end_ch[1];
            int ms_cnt = ((max_nz + 17) / 18 + 1) * 18;
            if (ms_cnt > 576) ms_cnt = 576;
            nz_end_ch[0] = nz_end_ch[1] = max_nz;
            mp3_ms_stereo_mac(ist->xr_q18[0], ist->xr_q18[1], ms_cnt);
        }

        if (ist->pub.dec_channels == 1 && hdr.channels == 2) {
            int max_nz = (nz_end_ch[0] > nz_end_ch[1]) ? nz_end_ch[0] : nz_end_ch[1];
            int cnt = ((max_nz + 17) / 18 + 1) * 18;
            if (cnt > 576) cnt = 576;
            for (int k = 0; k < cnt; k++) {
                ist->xr_q18[0][k] = (ist->xr_q18[0][k] + ist->xr_q18[1][k]) >> 1;
            }
            MP3GranuleSideInfo *gsi0 = &side_info.granule[gr][0];
            int bt = gsi0->window_switching_flag ? gsi0->block_type : 0;
            mp3_synthesize_granule_bt_q18_ctx(&ist->synth, 0,
                                              (const int32_t (*)[18])ist->xr_q18[0],
                                              (int16_t *)pcm[0] + gr * 576,
                                              bt, gsi0->mixed_block_flag, max_nz);
        } else {
            for (int ch = 0; ch < hdr.channels; ch++) {
                MP3GranuleSideInfo *gsi = &side_info.granule[gr][ch];
                int bt = gsi->window_switching_flag ? gsi->block_type : 0;
                int16_t *dst = (int16_t *)pcm[ch] + gr * 576;
                if (dst) {
                    mp3_synthesize_granule_bt_q18_ctx(&ist->synth, ch,
                                                      (const int32_t (*)[18])ist->xr_q18[ch],
                                                      dst, bt, gsi->mixed_block_flag, nz_end_ch[ch]);
                }
            }
        }
    }

    ist->samples_played += 1152;
    return 1152;
}

LONG LIB_MPEGA_seek(REG(a6, struct PrivateBase *pb), REG(a0, MPEGA_STREAM *ms), REG(d0, ULONG ms_time_position))
{
    (void)pb;
    if (!ms) return MPEGA_ERR_BADVALUE;
    InternalStream *ist = (InternalStream *)ms;
    if (ist->fmt == FMT_AC3) {
        LONG byte_pos = (ist->pub.bitrate > 0) ? (LONG)((uint64_t)ms_time_position * (uint64_t)ist->pub.bitrate / 8ULL) : 0;
        if (byte_pos < 0) byte_pos = 0;
        if (stream_seek_raw(ist, byte_pos) != 0) return MPEGA_ERR_EOF;
        ist->file_pos = byte_pos;
        ist->in_pos = 0;
        ist->in_len = 0;
        ist->eof = 0;
        ist->ac3_blk_idx = 6;
        if (ist->pub.frequency > 0) {
            uint32_t freq = (uint32_t)ist->pub.frequency;
            ist->samples_played = (ms_time_position / 1000UL) * freq + ((ms_time_position % 1000UL) * freq) / 1000UL;
        }
        return MPEGA_ERR_NONE;
    }
    if (ist->fmt == FMT_VORBIS) {
        if (ms_time_position == 0 || ist->stream_size <= ist->opus_data_start) {
            if (stream_seek_raw(ist, ist->opus_data_start) != 0) return MPEGA_ERR_EOF;
            ist->file_pos = ist->opus_data_start;
            ist->in_pos = 0;
            ist->in_len = 0;
            ist->eof = 0;
            ist->ogg_seg_cnt = 0;
            ist->ogg_seg_idx = 0;
            vorbis_synthesis_restart(&ist->vorbis_vd);
            ist->samples_played = 0;
            return MPEGA_ERR_NONE;
        }
        uint64_t rate = (ist->vorbis_vi.rate > 0) ? (uint64_t)ist->vorbis_vi.rate : 44100ULL;
        uint64_t target_g = (uint64_t)ms_time_position * rate / 1000ULL;
        LONG lo = ist->opus_data_start;
        LONG hi = ist->stream_size;
        LONG best_pos = ist->opus_data_start;
        for (int iter = 0; iter < 10 && hi - lo > 4096; iter++) {
            LONG mid = lo + ((hi - lo) >> 1);
            if (iter == 0 && ist->pub.ms_duration > 0 && ms_time_position < ist->pub.ms_duration) {
                LONG span = hi - lo;
                LONG est = lo + (LONG)((uint64_t)span * (uint64_t)ms_time_position / (uint64_t)ist->pub.ms_duration) - 8192;
                if (est > lo && est < hi) mid = est;
            }
            LONG pg_pos = 0;
            uint64_t pg_g = 0;
            if (!ogg_scan_page_from(ist, mid, &pg_pos, &pg_g, 0)) {
                hi = mid;
                continue;
            }
            if (pg_g <= target_g) {
                best_pos = pg_pos;
                lo = pg_pos + 27;
            } else {
                hi = mid;
            }
        }
        if (stream_seek_raw(ist, best_pos) != 0) return MPEGA_ERR_EOF;
        ist->file_pos = best_pos;
        ist->in_pos = 0;
        ist->in_len = 0;
        ist->eof = 0;
        ist->ogg_seg_cnt = 0;
        ist->ogg_seg_idx = 0;
        vorbis_synthesis_restart(&ist->vorbis_vd);
        ist->samples_played = (ULONG)target_g;
        return MPEGA_ERR_NONE;
    }

    if (ist->fmt == FMT_OPUS) {
        if (ms_time_position == 0 || ist->stream_size <= ist->opus_data_start) {
            if (stream_seek_raw(ist, ist->opus_data_start) != 0) return MPEGA_ERR_EOF;
            ist->file_pos = ist->opus_data_start;
            ist->in_pos = 0;
            ist->in_len = 0;
            ist->eof = 0;
            ist->ogg_seg_cnt = 0;
            ist->ogg_seg_idx = 0;
            ist->opus_ring_pos = 0;
            ist->opus_ring_len = 0;
            ist->opus_skip_rem = ist->opus_preskip;
            opus_decoder_ctl(ist->opus_dec, OPUS_RESET_STATE);
            ist->samples_played = 0;
            return MPEGA_ERR_NONE;
        }
        uint64_t target_g = (uint64_t)ms_time_position * 48ULL + (uint64_t)ist->opus_preskip;
        uint64_t preroll_g = (target_g > 3840ULL + (uint64_t)ist->opus_preskip)
                           ? (target_g - 3840ULL) : (uint64_t)ist->opus_preskip;
        LONG lo = ist->opus_data_start;
        LONG hi = ist->stream_size;
        LONG best_pos = ist->opus_data_start;
        int iter;
        for (iter = 0; iter < 10 && hi - lo > 4096; iter++) {
            LONG mid = lo + ((hi - lo) >> 1);
            if (iter == 0 && ist->pub.ms_duration > 0 && ms_time_position < ist->pub.ms_duration) {
                LONG span = hi - lo;
                LONG est = lo + (LONG)((uint64_t)span * (uint64_t)ms_time_position / (uint64_t)ist->pub.ms_duration) - 8192;
                if (est > lo && est < hi) mid = est;
            }
            LONG pg_pos = 0;
            uint64_t pg_g = 0;
            if (!ogg_scan_page_from(ist, mid, &pg_pos, &pg_g, 0)) {
                hi = mid;
                continue;
            }
            if (pg_g <= preroll_g) {
                best_pos = pg_pos;
                lo = pg_pos + 27;
            } else {
                hi = mid;
            }
        }
        if (stream_seek_raw(ist, best_pos) != 0) return MPEGA_ERR_EOF;
        ist->file_pos = best_pos;
        ist->in_pos = 0;
        ist->in_len = 0;
        ist->eof = 0;
        ist->ogg_seg_cnt = 0;
        ist->ogg_seg_idx = 0;
        ist->opus_ring_pos = 0;
        ist->opus_ring_len = 0;
        ist->opus_skip_rem = 0;
        opus_decoder_ctl(ist->opus_dec, OPUS_RESET_STATE);
        /* Pre-roll up to 4 frames (80 ms) to warm up MDCT overlap */
        int pr;
        for (pr = 0; pr < 4; pr++) {
            int pkt_len = 0;
            if (!ogg_next_packet(ist, ist->opus_pkt, &pkt_len)) break;
            opus_decode(ist->opus_dec, ist->opus_pkt, (opus_int32)pkt_len, ist->opus_pcm, 5760, 0);
        }
        ist->samples_played = (ULONG)((uint64_t)ms_time_position * 48ULL);
        return MPEGA_ERR_NONE;
    }
    LONG byte_pos = (ist->pub.bitrate > 0) ? (LONG)((ms_time_position >> 3) * (uint32_t)ist->pub.bitrate) : 0;
    if (byte_pos < 0) byte_pos = 0;
    if (stream_seek_raw(ist, byte_pos) != 0) return MPEGA_ERR_EOF;
    ist->file_pos = byte_pos;
    ist->in_pos = 0;
    ist->in_len = 0;
    ist->eof = 0;
    ist->res_len = 0;
    ist->aac_ring_pos = 0;
    ist->aac_ring_len = 0;
    {
        int saved_fast_ammx = ist->synth.fast_ammx;
        memset(&ist->synth, 0, sizeof(ist->synth));
        ist->synth.fast_ammx = saved_fast_ammx;
    }
    if (ist->pub.frequency > 0) {
        uint32_t freq = (uint32_t)ist->pub.frequency;
        ist->samples_played = (ms_time_position / 1000UL) * freq + ((ms_time_position % 1000UL) * freq) / 1000UL;
    }
    return MPEGA_ERR_NONE;
}

LONG LIB_MPEGA_time(REG(a6, struct PrivateBase *pb), REG(a0, MPEGA_STREAM *ms), REG(a1, ULONG *ms_time_position))
{
    (void)pb;
    if (!ms || !ms_time_position) return MPEGA_ERR_BADVALUE;
    InternalStream *ist = (InternalStream *)ms;
    if (ist->pub.frequency > 0) {
        uint32_t freq = (uint32_t)ist->pub.frequency;
        *ms_time_position = (ist->samples_played / freq) * 1000UL + ((ist->samples_played % freq) * 1000UL) / freq;
    } else {
        *ms_time_position = 0UL;
    }
    return MPEGA_ERR_NONE;
}

LONG LIB_MPEGA_find_sync(REG(a6, struct PrivateBase *pb), REG(a0, UBYTE *buffer), REG(d0, LONG buffer_size))
{
    (void)pb;
    if (!buffer || buffer_size < 4) return MPEGA_ERR_NO_SYNC;
    int off = mp3_find_sync((const uint8_t *)buffer, (int)buffer_size);
    if (off >= 0) return (LONG)off;
    off = adts_find_sync((const uint8_t *)buffer, (int)buffer_size);
    if (off >= 0) return (LONG)off;
    for (LONG i = 0; i + 1 < buffer_size; i++) {
        if (buffer[i] == 0x0B && buffer[i + 1] == 0x77) return i;
    }
    return MPEGA_ERR_NO_SYNC;
}

LONG LIB_MPEGA_scale(REG(a6, struct PrivateBase *pb), REG(a0, MPEGA_STREAM *ms), REG(d0, LONG scale_percent))
{
    (void)pb;
    if (!ms) return MPEGA_ERR_BADVALUE;
    InternalStream *ist = (InternalStream *)ms;
    ist->scale_percent = (int)scale_percent;
    return MPEGA_ERR_NONE;
}
