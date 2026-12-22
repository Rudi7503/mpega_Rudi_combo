#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include "mp3_def.h"

#ifdef __AMIGA__
#include <proto/exec.h>
#include <proto/dos.h>
#include <exec/memory.h>
#include <exec/interrupts.h>
#include <hardware/intbits.h>
#endif

#define CHUNK_FRAMES 16
#define CHUNK_SAMPLES (1152 * CHUNK_FRAMES)
#define CHUNK_BYTES (CHUNK_SAMPLES * 4)
#define ARNE_VOLUME 0x8080 /* left 128, right 128 */

static int16_t *pcm_buf[2] = {NULL, NULL};
static void *raw_pcm_buf[2] = {NULL, NULL};
static int cur_fill_buf = 0;
static uint32_t cur_fill_samples = 0;
static int is_stereo = 2;
static int audio_sample_rate = 44100;

#ifdef __AMIGA__
static struct Task *main_task = NULL;
static uint32_t audio_sig_mask = 0;
static int8_t sig_bit = -1;
static uint16_t aud_int_bit = 0;
static int active_ch = -1;
static struct Interrupt audio_int_node;
static int int_installed = 0;
static int dma_started = 0;
static int need_wait_for_free = 0;
static int16_t dummy_buf[4] = {0, 0, 0, 0};

static int audio_isr(void)
{
    *((volatile uint16_t *)0xDFF09C) = aud_int_bit;
    Signal(main_task, audio_sig_mask);
    return 0;
}

static void queue_dma_buffer(int buf_idx)
{
    uint32_t base = 0xDFF400 + (uint32_t)(active_ch * 0x10);
    uint32_t hw_len = CHUNK_BYTES / 8; /* Stereo 16-bit: 8 bytes per unit */
    CacheClearE(pcm_buf[buf_idx], CHUNK_BYTES, CACRF_ClearD);

    if (!dma_started) {
        uint16_t per = (uint16_t)(3546895 / audio_sample_rate);
        *((volatile uint16_t *)(base + 0x08)) = ARNE_VOLUME;
        *((volatile uint16_t *)(base + 0x0A)) = 0x0005; /* 16-bit stereo, looping */
        *((volatile uint16_t *)(base + 0x0C)) = per;

        CacheClearE(dummy_buf, sizeof(dummy_buf), CACRF_ClearD);
        *((volatile uint32_t *)(base + 0x00)) = (uint32_t)dummy_buf;
        *((volatile uint32_t *)(base + 0x04)) = 1;

        *((volatile uint16_t *)0xDFF09C) = aud_int_bit;
        *((volatile uint16_t *)0xDFF09A) = (uint16_t)(0xC000 | aud_int_bit);
        *((volatile uint16_t *)0xDFF096) = (uint16_t)(0x8000 | (1 << active_ch));

        *((volatile uint32_t *)(base + 0x00)) = (uint32_t)pcm_buf[buf_idx];
        *((volatile uint32_t *)(base + 0x04)) = hw_len;
        dma_started = 1;
    } else {
        *((volatile uint32_t *)(base + 0x00)) = (uint32_t)pcm_buf[buf_idx];
        *((volatile uint32_t *)(base + 0x04)) = hw_len;
    }
}
#endif

int arne_audio_init(int sample_rate, int channels)
{
    int i;
    is_stereo = (channels > 1) ? 2 : 1;
    audio_sample_rate = (sample_rate > 0) ? sample_rate : 44100;
    cur_fill_buf = 0;
    cur_fill_samples = 0;

    for (i = 0; i < 2; i++) {
#ifdef __AMIGA__
        raw_pcm_buf[i] = AllocMem(CHUNK_BYTES + 16, MEMF_ANY | MEMF_CLEAR);
        if (!raw_pcm_buf[i]) return -1;
        pcm_buf[i] = (int16_t *)(((uintptr_t)raw_pcm_buf[i] + 7) & ~(uintptr_t)7);
#else
        if (posix_memalign((void **)&raw_pcm_buf[i], 8, CHUNK_BYTES + 16) != 0) return -1;
        pcm_buf[i] = (int16_t *)raw_pcm_buf[i];
#endif
    }

#ifdef __AMIGA__
    active_ch = -1;
    dma_started = 0;
    need_wait_for_free = 0;
    int_installed = 0;

    for (i = 0; i < 4; i++) {
        if ((*((volatile uint16_t *)0xDFF002) & (1 << i)) == 0) {
            active_ch = i;
            break;
        }
    }
    if (active_ch < 0) {
        return -1;
    }

    main_task = FindTask(NULL);
    sig_bit = AllocSignal(-1);
    if (sig_bit < 0) {
        return -1;
    }
    audio_sig_mask = 1UL << sig_bit;
    aud_int_bit = (uint16_t)(1U << (7 + active_ch));

    memset(&audio_int_node, 0, sizeof(audio_int_node));
    audio_int_node.is_Node.ln_Type = NT_INTERRUPT;
    audio_int_node.is_Node.ln_Pri  = 10;
    audio_int_node.is_Node.ln_Name = "MP3_Arne_Audio";
    audio_int_node.is_Data         = NULL;
    audio_int_node.is_Code         = (void (*)())audio_isr;

    AddIntServer(INTB_AUD0 + active_ch, &audio_int_node);
    int_installed = 1;
#endif
    return 0;
}

void arne_audio_play_frame(const int16_t *pcm, int num_samples)
{
    int i;
    if (!pcm_buf[cur_fill_buf]) return;

#ifdef __AMIGA__
    if (need_wait_for_free) {
        Wait(audio_sig_mask | SIGBREAKF_CTRL_C);
        need_wait_for_free = 0;
        if (SetSignal(0L, 0L) & SIGBREAKF_CTRL_C) {
            return;
        }
    }
#endif

    if (cur_fill_samples + (uint32_t)num_samples > CHUNK_SAMPLES) {
#ifdef __AMIGA__
        uint32_t rem = CHUNK_SAMPLES - cur_fill_samples;
        if (rem > 0) {
            memset(pcm_buf[cur_fill_buf] + cur_fill_samples * 2, 0, rem * 4);
        }
        queue_dma_buffer(cur_fill_buf);
        cur_fill_buf ^= 1;
        cur_fill_samples = 0;
        Wait(audio_sig_mask | SIGBREAKF_CTRL_C);
        if (SetSignal(0L, 0L) & SIGBREAKF_CTRL_C) {
            return;
        }
#else
        cur_fill_buf ^= 1;
        cur_fill_samples = 0;
#endif
    }

    if (is_stereo == 2) {
        memcpy(pcm_buf[cur_fill_buf] + cur_fill_samples * 2, pcm, (size_t)num_samples * 4);
    } else {
        int16_t *dest = pcm_buf[cur_fill_buf] + cur_fill_samples * 2;
        for (i = 0; i < num_samples; i++) {
            dest[i * 2]     = pcm[i];
            dest[i * 2 + 1] = pcm[i];
        }
    }
    cur_fill_samples += (uint32_t)num_samples;

    if (cur_fill_samples >= CHUNK_SAMPLES) {
#ifdef __AMIGA__
        queue_dma_buffer(cur_fill_buf);
        cur_fill_buf ^= 1;
        cur_fill_samples = 0;
        need_wait_for_free = 1;
#else
        cur_fill_buf ^= 1;
        cur_fill_samples = 0;
#endif
    }
}

void arne_audio_close(void)
{
    int i;
#ifdef __AMIGA__
    if (active_ch >= 0) {
        if (cur_fill_samples > 0 && pcm_buf[cur_fill_buf]) {
            if (need_wait_for_free) {
                Wait(audio_sig_mask | SIGBREAKF_CTRL_C);
                need_wait_for_free = 0;
            }
            if (cur_fill_samples < CHUNK_SAMPLES) {
                memset(pcm_buf[cur_fill_buf] + cur_fill_samples * 2, 0,
                       (CHUNK_SAMPLES - cur_fill_samples) * 4);
            }
            queue_dma_buffer(cur_fill_buf);
        }
        if (dma_started && !(SetSignal(0L, 0L) & SIGBREAKF_CTRL_C)) {
            Wait(audio_sig_mask | SIGBREAKF_CTRL_C);
            Wait(audio_sig_mask | SIGBREAKF_CTRL_C);
        }
        *((volatile uint16_t *)0xDFF096) = (uint16_t)(1 << active_ch);
        *((volatile uint16_t *)0xDFF09A) = aud_int_bit;
    }
    if (int_installed) {
        RemIntServer(INTB_AUD0 + active_ch, &audio_int_node);
        int_installed = 0;
    }
    if (sig_bit >= 0) {
        FreeSignal(sig_bit);
        sig_bit = -1;
        audio_sig_mask = 0;
    }
    active_ch = -1;
    dma_started = 0;
#endif

    for (i = 0; i < 2; i++) {
        if (raw_pcm_buf[i]) {
#ifdef __AMIGA__
            FreeMem(raw_pcm_buf[i], CHUNK_BYTES + 16);
#else
            free(raw_pcm_buf[i]);
#endif
            raw_pcm_buf[i] = NULL;
            pcm_buf[i] = NULL;
        }
    }
}
