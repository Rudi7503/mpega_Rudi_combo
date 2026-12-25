/*
 * mpega_lib.c - AmigaOS mpega.library (68080 MAC + AMMX Layer III Decoder)
 * Build with: -O2 -m68020 -m68881 -ffast-math -fomit-frame-pointer -noixemul -nostartfiles -fno-defer-pop -DMPEGA_LIBRARY_BUILD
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

#define REG(reg, arg) arg __asm(#reg)

#define LIB_VERSION  2
#define LIB_REVISION 4
#ifndef LIB_NAME
#define LIB_NAME     "mpega.library"
#endif
#define LIB_ID       "mpega 2.4 (14.12.26) [68080 MAC+AMMX]\r\n"

struct PrivateBase {
    struct Library pv_Lib;
    BPTR           pv_SegList;
};

struct ExecBase   *SysBase = NULL;
struct DosLibrary *DOSBase = NULL;
struct Library    *UtilityBase = NULL;

extern void *memcpy(void *dst, const void *src, size_t n);
extern void *memmove(void *dst, const void *src, size_t n);
extern void *memset(void *dst, int c, size_t n);
extern void mp3_ms_stereo_mac(int32_t *left_q18, int32_t *right_q18, int count);

#define IN_BUF_SIZE 8192

typedef struct {
    MPEGA_STREAM  pub;
    struct Hook  *bs_access;
    APTR          bs_handle;
    BPTR          dos_fh;
    LONG          stream_size;
    LONG          file_pos;
    int           force_mono;
    int           scale_percent;
    ULONG         samples_played;

    uint8_t       in_buf[IN_BUF_SIZE];
    int           in_pos;
    int           in_len;
    int           eof;

    uint8_t       frame_buf[2048];
    uint8_t       reservoir[8192 + 8];
    int           res_len;
    MP3SideInfo   side_info;
    int32_t       is_samples[576];
    int32_t       xr_q18[2][576];
    MP3SynthState synth;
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

/* First entry point must not be jumped into accidentally */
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
    if (UtilityBase) { CloseLibrary(UtilityBase); UtilityBase = NULL; }
    if (DOSBase)     { CloseLibrary((struct Library *)DOSBase); DOSBase = NULL; }
}

struct Library *LibInit(REG(d0, struct PrivateBase *pb), REG(a0, BPTR seglist), REG(a6, struct ExecBase *sysbase))
{
    SysBase = sysbase;
    DOSBase = (struct DosLibrary *)OpenLibrary("dos.library", 36);
    UtilityBase = OpenLibrary("utility.library", 36);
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

    while (ist->in_len < needed) {
        LONG got = stream_read_raw(ist, ist->in_buf + ist->in_len, IN_BUF_SIZE - ist->in_len);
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
            if (avail > 3) {
                ist->in_pos = ist->in_len - 3;
            } else {
                ist->in_pos = ist->in_len;
            }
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

MPEGA_STREAM *LIB_MPEGA_open(REG(a6, struct PrivateBase *pb), REG(a0, char *stream_name), REG(a1, MPEGA_CTRL *ctrl))
{
    (void)pb;
    InternalStream *ist = (InternalStream *)AllocVec(sizeof(InternalStream), MEMF_ANY | MEMF_CLEAR);
    if (!ist) return NULL;

    ist->scale_percent = 100;

    if (ctrl && ctrl->bs_access) {
        MPEGA_ACCESS acc;
        acc.func = MPEGA_BSFUNC_OPEN;
        acc.data.open.stream_name = stream_name;
        acc.data.open.buffer_size = ctrl->stream_buffer_size > 0 ? ctrl->stream_buffer_size : IN_BUF_SIZE;
        acc.data.open.stream_size = 0;
        ist->bs_access = ctrl->bs_access;
        ist->bs_handle = (APTR)CallHookPkt(ist->bs_access, NULL, &acc);
        if (!ist->bs_handle) {
            FreeVec(ist);
            return NULL;
        }
        ist->stream_size = acc.data.open.stream_size;
    } else {
        if (!stream_name) {
            FreeVec(ist);
            return NULL;
        }
        ist->dos_fh = Open((CONST_STRPTR)stream_name, MODE_OLDFILE);
        if (!ist->dos_fh) {
            FreeVec(ist);
            return NULL;
        }
        Seek(ist->dos_fh, 0, OFFSET_END);
        ist->stream_size = Seek(ist->dos_fh, 0, OFFSET_BEGINNING);
    }

    skip_id3v2(ist);

    /* Probe first valid frame header without consuming it */
    MP3Header hdr;
    int saved_pos = ist->in_pos;
    if (!read_next_frame(ist, &hdr)) {
        LIB_MPEGA_close(pb, &ist->pub);
        return NULL;
    }
    /* Rewind in_pos back to frame start so decode_frame decodes frame 0 */
    ist->in_pos -= hdr.frame_size;
    if (ist->in_pos < 0) ist->in_pos = saved_pos;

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
    ist->pub.private_bit   = 0;
    ist->pub.copyright     = 0;
    ist->pub.original      = 0;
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

    MP3Header hdr;
    const uint8_t *fptr = read_next_frame_ptr(ist, &hdr);
    if (!fptr) {
        return MPEGA_ERR_EOF;
    }

    if (hdr.layer == 2) {
        return (LONG)mp2_decode_frame(fptr, &hdr, &ist->synth,
                                      (int16_t *)pcm[0],
                                      (pcm[1] ? (int16_t *)pcm[1] : (int16_t *)pcm[0]),
                                      ist->force_mono);
    }

    int hdr_off = 4 + (hdr.error_protection == 0 ? 2 : 0);
    BitStream bs;
    MP3SideInfo *side_info = &ist->side_info;
    bs_init(&bs, fptr + hdr_off, hdr.frame_size - hdr_off);
    mp3_parse_side_info(&bs, &hdr, side_info);

    int main_len = hdr.frame_size - hdr_off - hdr.side_info_size;
    const uint8_t *main_ptr = fptr + hdr_off + hdr.side_info_size;
    int mdb = side_info->main_data_begin;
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
        br.buffer = (uint8_t *)main_ptr;
        br.bit_offset = 0;
        br.size_in_bits = 0;
    }

    for (int gr = 0; gr < 2; gr++) {
        int nz_end_ch[2] = {576, 576};
        for (int ch = 0; ch < hdr.channels; ch++) {
            GranuleInfo *gi = &side_info->granule[gr][ch];
            gi->sample_rate_idx       = hdr.sample_rate_index;
            gi->granule_idx           = gr;
            gi->scfsi_band[0]         = side_info->scfsi[ch][0];
            gi->scfsi_band[1]         = side_info->scfsi[ch][1];
            gi->scfsi_band[2]         = side_info->scfsi[ch][2];
            gi->scfsi_band[3]         = side_info->scfsi[ch][3];
            int has_scfsi = side_info->scfsi[ch][0] | side_info->scfsi[ch][1] |
                            side_info->scfsi[ch][2] | side_info->scfsi[ch][3];
            if (gr == 1 && has_scfsi) {
                memcpy(gi->scalefac_l, side_info->granule[0][ch].scalefac_l,
                       sizeof(gi->scalefac_l));
            }
            nz_end_ch[ch] = huffman_decode_granule(&br, gi, ist->is_samples);
            nz_end_ch[ch] = dequantize_samples_q18(ist->is_samples, ist->xr_q18[ch], gi, nz_end_ch[ch]);
        }

        if (hdr.channels == 2 && hdr.channel_mode == 1 && (hdr.mode_extension & 2)) {
            int max_nz = (nz_end_ch[0] > nz_end_ch[1]) ? nz_end_ch[0] : nz_end_ch[1];
            int ms_cnt = ((max_nz + 17) / 18 + 1) * 18;
            if (ms_cnt > 576) ms_cnt = 576;
            nz_end_ch[0] = nz_end_ch[1] = max_nz;
            mp3_ms_stereo_mac(ist->xr_q18[0], ist->xr_q18[1], ms_cnt);
        }

        if (ist->pub.dec_channels == 1 && hdr.channels == 2) {
            /* Force-mono mix in Q18 before synthesis => only 1 synthesis pass! */
            int max_nz = (nz_end_ch[0] > nz_end_ch[1]) ? nz_end_ch[0] : nz_end_ch[1];
            int cnt = ((max_nz + 17) / 18 + 1) * 18;
            if (cnt > 576) cnt = 576;
            for (int k = 0; k < cnt; k++) {
                ist->xr_q18[0][k] = (ist->xr_q18[0][k] + ist->xr_q18[1][k]) >> 1;
            }
            MP3GranuleSideInfo *gsi0 = &side_info->granule[gr][0];
            int bt = gsi0->window_switching_flag ? gsi0->block_type : 0;
            mp3_synthesize_granule_bt_q18_ctx(&ist->synth, 0,
                                              (const int32_t (*)[18])ist->xr_q18[0],
                                              (int16_t *)pcm[0] + gr * 576,
                                              bt, gsi0->mixed_block_flag, max_nz);
        } else {
            for (int ch = 0; ch < hdr.channels; ch++) {
                MP3GranuleSideInfo *gsi = &side_info->granule[gr][ch];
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
    LONG byte_pos = (ist->pub.bitrate > 0) ? (LONG)((ms_time_position >> 3) * (uint32_t)ist->pub.bitrate) : 0;
    if (byte_pos < 0) byte_pos = 0;
    if (stream_seek_raw(ist, byte_pos) != 0) return MPEGA_ERR_EOF;
    ist->file_pos = byte_pos;
    ist->in_pos = 0;
    ist->in_len = 0;
    ist->eof = 0;
    ist->res_len = 0;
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
    return (off >= 0) ? (LONG)off : MPEGA_ERR_NO_SYNC;
}

LONG LIB_MPEGA_scale(REG(a6, struct PrivateBase *pb), REG(a0, MPEGA_STREAM *ms), REG(d0, LONG scale_percent))
{
    (void)pb;
    if (!ms) return MPEGA_ERR_BADVALUE;
    InternalStream *ist = (InternalStream *)ms;
    ist->scale_percent = (int)scale_percent;
    return MPEGA_ERR_NONE;
}
