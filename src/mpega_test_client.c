/* mpega_test_client.c - Tests drop-in mpega.library with MP3/MP2/AAC/Opus */
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <exec/types.h>
#include <proto/exec.h>
#include <proto/dos.h>
#include "libraries/mpega.h"

struct Library *MPEGABase = NULL;

#define MPEGA_open(name, ctrl) \
    LP2(30, MPEGA_STREAM *, MPEGA_open, char *, name, a0, MPEGA_CTRL *, ctrl, a1, struct Library *, MPEGABase)
#define MPEGA_close(ms) \
    LP1NR(36, MPEGA_close, MPEGA_STREAM *, ms, a0, struct Library *, MPEGABase)
#define MPEGA_decode_frame(ms, pcm) \
    LP2(42, LONG, MPEGA_decode_frame, MPEGA_STREAM *, ms, a0, WORD **, pcm, a1, struct Library *, MPEGABase)
#define MPEGA_seek(ms, pos) \
    LP2(48, LONG, MPEGA_seek, MPEGA_STREAM *, ms, a0, ULONG, pos, d0, struct Library *, MPEGABase)
#define MPEGA_time(ms, pos) \
    LP2(54, LONG, MPEGA_time, MPEGA_STREAM *, ms, a0, ULONG *, pos, a1, struct Library *, MPEGABase)

static uint32_t get_ticks_50hz(void)
{
    struct DateStamp ds;
    DateStamp(&ds);
    return (uint32_t)ds.ds_Minute * 3000U + (uint32_t)ds.ds_Tick;
}

int main(int argc, char **argv)
{
    if (argc < 3) {
        printf("Usage: mpega_test_client <mpega.library> <audio_file> [out.wav]\n");
        return 1;
    }
    MPEGABase = OpenLibrary((CONST_STRPTR)argv[1], 2);
    if (!MPEGABase) {
        printf("Failed to OpenLibrary(%s, 2)\n", argv[1]);
        return 1;
    }
    printf("Opened %s v%d.%d\n", argv[1], (int)MPEGABase->lib_Version, (int)MPEGABase->lib_Revision);

    MPEGA_CTRL ctrl;
    memset(&ctrl, 0, sizeof(ctrl));
    ctrl.stream_buffer_size = 16384;

    MPEGA_STREAM *ms = MPEGA_open(argv[2], &ctrl);
    if (!ms) {
        printf("MPEGA_open(%s) failed!\n", argv[2]);
        CloseLibrary(MPEGABase);
        return 1;
    }
    printf("Stream: layer=%d ch=%d dec_ch=%d freq=%ld bitrate=%d dur=%lu ms\n",
           (int)ms->layer, (int)ms->channels, (int)ms->dec_channels,
           (long)ms->frequency, (int)ms->bitrate, (unsigned long)ms->ms_duration);

    if (argc >= 4) {
        ULONG seek_ms = (ULONG)atoi(argv[3]);
        LONG sr = MPEGA_seek(ms, seek_ms);
        ULONG cur_ms = 0;
        MPEGA_time(ms, &cur_ms);
        printf("Seek(%lu ms) -> ret=%ld, time=%lu ms\n", (unsigned long)seek_ms, (long)sr, (unsigned long)cur_ms);
    }

    static WORD pcm_l[MPEGA_PCM_SIZE];
    static WORD pcm_r[MPEGA_PCM_SIZE];
    WORD *pcm[MPEGA_MAX_CHANNELS] = { pcm_l, pcm_r };

    uint32_t frames = 0, total_samples = 0;
    uint32_t t0 = get_ticks_50hz();
    for (;;) {
        LONG n = MPEGA_decode_frame(ms, pcm);
        if (n == MPEGA_ERR_EOF || n <= 0) break;
        frames++;
        total_samples += (uint32_t)n;
    }
    uint32_t dt = get_ticks_50hz() - t0;
    uint32_t ms_elapsed = dt * 20U;
    uint32_t audio_ms = (ms->frequency > 0) ? (uint32_t)((double)total_samples * 1000.0 / (double)ms->frequency) : 0;
    double rt = (ms_elapsed > 0) ? ((double)audio_ms / (double)ms_elapsed) : 0.0;
    printf("Decoded: frames=%u samples=%u audio=%u ms elapsed=%u ms realtime=%.2fx\n",
           (unsigned)frames, (unsigned)total_samples, (unsigned)audio_ms, (unsigned)ms_elapsed, rt);

    MPEGA_close(ms);
    CloseLibrary(MPEGABase);
    return 0;
}
