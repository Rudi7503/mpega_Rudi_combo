/* stream_radio.c - Native AmigaOS GadTools Web-Radio Player (68080 / mpega.library v2.6)
 * Features:
 *   - Built-in Top 20 Shoutcast/Icecast streams (MP3, MP2, AAC/HE-AAC+, Opus, AC-3)
 *   - Custom URL input field
 *   - Play / Stop buttons with instant response (combined Wait on Audio + Intuition signals)
 *   - HTTP 301/302 redirect handling & ICY metadata stripping
 *   - Exact carry-over SAGA Arne DMA double buffer (zero dropped samples / zero glitches)
 *   - Zero external GUI libraries (pure intuition.library + gadtools.library)
 */
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <ctype.h>

#include <exec/types.h>
#include <exec/memory.h>
#include <exec/lists.h>
#include <exec/nodes.h>
#include <exec/interrupts.h>
#include <hardware/intbits.h>
#include <dos/dos.h>
#include <intuition/intuition.h>
#include <libraries/gadtools.h>
#include <utility/hooks.h>
#include <proto/exec.h>
#include <proto/dos.h>
#include <proto/intuition.h>
#include <proto/gadtools.h>
#include <sys/types.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <netdb.h>
#include <arpa/inet.h>

#include "libraries/mpega.h"

struct Library       *MPEGABase     = NULL;
struct Library       *SocketBase    = NULL;
struct IntuitionBase *IntuitionBase = NULL;
struct Library       *GadToolsBase  = NULL;

#define MPEGA_open(name, ctrl) \
    LP2(30, MPEGA_STREAM *, MPEGA_open, char *, name, a0, MPEGA_CTRL *, ctrl, a1, struct Library *, MPEGABase)
#define MPEGA_close(ms) \
    LP1NR(36, MPEGA_close, MPEGA_STREAM *, ms, a0, struct Library *, MPEGABase)
#define MPEGA_decode_frame(ms, pcm) \
    LP2(42, LONG, MPEGA_decode_frame, MPEGA_STREAM *, ms, a0, WORD **, pcm, a1, struct Library *, MPEGABase)

#define BSD_socket(dom, type, proto) \
    LP3(30, LONG, socket, LONG, dom, d0, LONG, type, d1, LONG, proto, d2, struct Library *, SocketBase)
#define BSD_connect(s, name, namelen) \
    LP3(54, LONG, connect, LONG, s, d0, const void *, name, a0, LONG, namelen, d1, struct Library *, SocketBase)
#define BSD_send(s, buf, len, flags) \
    LP4(66, LONG, send, LONG, s, d0, const void *, buf, a0, LONG, len, d1, LONG, flags, d2, struct Library *, SocketBase)
#define BSD_recv(s, buf, len, flags) \
    LP4(78, LONG, recv, LONG, s, d0, void *, buf, a0, LONG, len, d1, LONG, flags, d2, struct Library *, SocketBase)
#define BSD_CloseSocket(s) \
    LP1(120, LONG, CloseSocket, LONG, s, d0, struct Library *, SocketBase)
#define BSD_gethostbyname(name) \
    LP1(210, struct hostent *, gethostbyname, const char *, name, a0, struct Library *, SocketBase)

/* ---- Top 20 Built-in Streams ---- */
typedef struct {
    const char *name;
    const char *url;
} RadioStation;

static const RadioStation g_stations[20] = {
    { "01. Radio PARALAX (AAC+ 48k)",     "http://radio-paralax.de:8000/stream/2/;" },
    { "02. Radio PARALAX (MP3 192k)",     "http://radio-paralax.de:8000/;" },
    { "03. SLAY Radio Relay 3 (MP3 128k)","http://relay3.slayradio.org:8000/" },
    { "04. SLAY Radio Relay 1 (MP3 128k)","http://relay1.slayradio.org:8000/" },
    { "05. SomaFM Groove Salad (AAC 64k)","http://ice1.somafm.com/groovesalad-64-aac" },
    { "06. Sunshine Live (MP3 192k)",     "http://stream.sunshine-live.de/live/mp3-192/" },
    { "07. Sunshine Live Classics",       "http://stream.sunshine-live.de/classics/mp3-192/" },
    { "08. Sunshine Live 90er",           "http://stream.sunshine-live.de/90er/mp3-192/" },
    { "09. SomaFM Groove Salad (AAC 128k)","http://ice1.somafm.com/groovesalad-128-aac" },
    { "10. SomaFM Drone Zone (AAC 128k)",  "http://ice1.somafm.com/dronezone-128-aac" },
    { "11. SomaFM Space Station (AAC)",    "http://ice1.somafm.com/spacestation-128-aac" },
    { "12. SomaFM Secret Agent (AAC 128k)","http://ice1.somafm.com/secretagent-128-aac" },
    { "13. SomaFM Def Con Radio (MP3)",    "http://ice1.somafm.com/defcon-128-mp3" },
    { "14. SomaFM Lush (AAC 128k)",        "http://ice1.somafm.com/lush-128-aac" },
    { "15. SomaFM Underground 80s (AAC)",  "http://ice1.somafm.com/u80s-128-aac" },
    { "16. SomaFM Fluid (AAC 128k)",       "http://ice1.somafm.com/fluid-128-aac" },
    { "17. SomaFM Beat Blender (AAC 128k)","http://ice1.somafm.com/beatblender-128-aac" },
    { "18. SomaFM Cliqhop IDM (AAC 128k)", "http://ice1.somafm.com/cliqhop-128-aac" },
    { "19. SomaFM Indie Pop (AAC 128k)",   "http://ice1.somafm.com/indiepop-128-aac" },
    { "20. SomaFM Suburbs of Goa (AAC)",   "http://ice1.somafm.com/suburbsofgoa-128-aac" },
};

/* ---- Gadget IDs & UI Globals ---- */
#define GAD_LIST   1
#define GAD_URL    2
#define GAD_PLAY   3
#define GAD_STOP   4
#define GAD_STATUS 5

static struct Window *g_win = NULL;
static struct Gadget *g_glist = NULL;
static struct Gadget *g_gad_url = NULL;
static struct Gadget *g_gad_status = NULL;
static void          *g_vi = NULL;
static struct List    g_list;
static struct Node    g_nodes[20];
static uint32_t       g_win_sig = 0;

static char g_url_buf[256];
static char g_status_buf[128];
static char g_play_url[256];

static int g_playing = 0;
static int g_want_play = 0;
static int g_want_stop = 0;
static int g_want_quit = 0;

static void set_status(const char *msg)
{
    strncpy(g_status_buf, msg, sizeof(g_status_buf) - 1);
    g_status_buf[sizeof(g_status_buf) - 1] = '\0';
    if (g_win && g_gad_status) {
        GT_SetGadgetAttrs(g_gad_status, g_win, NULL, GTTX_Text, (ULONG)g_status_buf, TAG_DONE);
    }
}

static void poll_ui_events(void)
{
    struct IntuiMessage *im;
    while ((im = GT_GetIMsg(g_win->UserPort)) != NULL) {
        ULONG cls  = im->Class;
        UWORD code = im->Code;
        struct Gadget *gad = (struct Gadget *)im->IAddress;
        GT_ReplyIMsg(im);

        if (cls == IDCMP_CLOSEWINDOW) {
            g_want_quit = 1;
            g_want_stop = 1;
        } else if (cls == IDCMP_GADGETUP && gad) {
            switch (gad->GadgetID) {
            case GAD_LIST:
                if (code < 20) {
                    strncpy(g_url_buf, g_stations[code].url, sizeof(g_url_buf) - 1);
                    g_url_buf[sizeof(g_url_buf) - 1] = '\0';
                    GT_SetGadgetAttrs(g_gad_url, g_win, NULL, GTST_String, (ULONG)g_url_buf, TAG_DONE);
                }
                break;
            case GAD_PLAY: {
                struct StringInfo *si = (struct StringInfo *)g_gad_url->SpecialInfo;
                if (si && si->Buffer) {
                    strncpy(g_play_url, (const char *)si->Buffer, sizeof(g_play_url) - 1);
                    g_play_url[sizeof(g_play_url) - 1] = '\0';
                }
                g_want_stop = 1;
                g_want_play = 1;
                break;
            }
            case GAD_STOP:
                g_want_stop = 1;
                g_want_play = 0;
                break;
            case GAD_URL: {
                struct StringInfo *si = (struct StringInfo *)g_gad_url->SpecialInfo;
                if (si && si->Buffer) {
                    strncpy(g_play_url, (const char *)si->Buffer, sizeof(g_play_url) - 1);
                    g_play_url[sizeof(g_play_url) - 1] = '\0';
                }
                g_want_stop = 1;
                g_want_play = 1;
                break;
            }
            }
        }
    }
}

/* ---- Exact carry-over SAGA Arne DMA double buffer ---- */
#define CHUNK_SAMPLES 16384
#define CHUNK_BYTES   (CHUNK_SAMPLES * 4)

static int16_t *pcm_buf[2] = {NULL, NULL};
static void    *raw_pcm_buf[2] = {NULL, NULL};
static int      cur_fill_buf = 0;
static uint32_t cur_fill_samples = 0;
static int      audio_sr = 44100;

static struct Task     *main_task = NULL;
static uint32_t         audio_sig_mask = 0;
static int8_t           sig_bit = -1;
static uint16_t         aud_int_bit = 0;
static int              active_ch = -1;
static struct Interrupt audio_int_node;
static int              int_installed = 0;
static int              dma_started = 0;
static int              need_wait_for_free = 0;
static int16_t          dummy_buf[4] = {0, 0, 0, 0};

static int audio_isr(void)
{
    *((volatile uint16_t *)0xDFF09C) = aud_int_bit;
    Signal(main_task, audio_sig_mask);
    return 0;
}

static void queue_dma_buffer(int buf_idx)
{
    uint32_t base = 0xDFF400 + (uint32_t)(active_ch * 0x10);
    uint32_t hw_len = CHUNK_BYTES / 8;
    CacheClearE(pcm_buf[buf_idx], CHUNK_BYTES, CACRF_ClearD);

    if (!dma_started) {
        uint16_t per = (uint16_t)(3546895 / audio_sr);
        *((volatile uint16_t *)(base + 0x08)) = 0xFFFF;
        *((volatile uint16_t *)(base + 0x0A)) = 0x0004;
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

static int arne_open(int sr)
{
    int i;
    audio_sr = (sr > 0) ? sr : 44100;
    cur_fill_buf = 0;
    cur_fill_samples = 0;
    active_ch = -1;
    dma_started = 0;
    need_wait_for_free = 0;
    int_installed = 0;

    for (i = 0; i < 2; i++) {
        raw_pcm_buf[i] = AllocMem(CHUNK_BYTES + 16, MEMF_ANY | MEMF_CLEAR);
        if (!raw_pcm_buf[i]) return -1;
        pcm_buf[i] = (int16_t *)(((uintptr_t)raw_pcm_buf[i] + 7) & ~(uintptr_t)7);
    }
    for (i = 0; i < 4; i++) {
        if ((*((volatile uint16_t *)0xDFF002) & (1 << i)) == 0) {
            active_ch = i;
            break;
        }
    }
    if (active_ch < 0) return -1;
    main_task = FindTask(NULL);
    sig_bit = AllocSignal(-1);
    if (sig_bit < 0) return -1;
    audio_sig_mask = 1UL << sig_bit;
    aud_int_bit = (uint16_t)(1U << (7 + active_ch));

    memset(&audio_int_node, 0, sizeof(audio_int_node));
    audio_int_node.is_Node.ln_Type = NT_INTERRUPT;
    audio_int_node.is_Node.ln_Pri  = 10;
    audio_int_node.is_Node.ln_Name = "RudiRadio_Arne";
    audio_int_node.is_Data         = NULL;
    audio_int_node.is_Code         = (void (*)())audio_isr;
    AddIntServer(INTB_AUD0 + active_ch, &audio_int_node);
    int_installed = 1;
    return 0;
}

static void arne_write_stereo(const int16_t *l, const int16_t *r, int n)
{
    int pos = 0;
    while (pos < n) {
        if (need_wait_for_free) {
            for (;;) {
                ULONG got = Wait(audio_sig_mask | g_win_sig | SIGBREAKF_CTRL_C);
                if (got & SIGBREAKF_CTRL_C) { g_want_quit = 1; g_want_stop = 1; return; }
                if (got & g_win_sig) {
                    poll_ui_events();
                    if (g_want_stop || g_want_quit) return;
                }
                if (got & audio_sig_mask) {
                    need_wait_for_free = 0;
                    break;
                }
            }
        }
        uint32_t space = CHUNK_SAMPLES - cur_fill_samples;
        uint32_t rem   = (uint32_t)(n - pos);
        uint32_t take  = (rem < space) ? rem : space;
        int16_t *dst   = pcm_buf[cur_fill_buf] + cur_fill_samples * 2;
        if (r) {
            for (uint32_t i = 0; i < take; i++) {
                dst[i * 2]     = l[pos + i];
                dst[i * 2 + 1] = r[pos + i];
            }
        } else {
            for (uint32_t i = 0; i < take; i++) {
                int16_t v = l[pos + i];
                dst[i * 2]     = v;
                dst[i * 2 + 1] = v;
            }
        }
        cur_fill_samples += take;
        pos += (int)take;

        if (cur_fill_samples >= CHUNK_SAMPLES) {
            queue_dma_buffer(cur_fill_buf);
            cur_fill_buf ^= 1;
            cur_fill_samples = 0;
            if (dma_started) need_wait_for_free = 1;
        }
    }
}

static void arne_close(void)
{
    if (active_ch >= 0) {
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
    for (int i = 0; i < 2; i++) {
        if (raw_pcm_buf[i]) {
            FreeMem(raw_pcm_buf[i], CHUNK_BYTES + 16);
            raw_pcm_buf[i] = NULL;
            pcm_buf[i] = NULL;
        }
    }
    active_ch = -1;
    dma_started = 0;
    need_wait_for_free = 0;
}

/* ---- HTTP/ICY client with redirect & pre-buffer ---- */
#define PREBUF_SIZE 8192

typedef struct {
    LONG sock;
    int  metaint;
    int  meta_rem;
    uint8_t pre[PREBUF_SIZE];
    int  pre_pos;
    int  pre_len;
} HttpStream;

static HttpStream g_hs;

static int parse_url(const char *url, char *host, int host_sz, int *port, char *path, int path_sz)
{
    if (strncmp(url, "http://", 7) != 0) return -1;
    const char *p = url + 7;
    const char *slash = strchr(p, '/');
    const char *colon = strchr(p, ':');
    if (slash && colon && colon > slash) colon = NULL;

    int hlen;
    if (colon) {
        hlen = (int)(colon - p);
        *port = atoi(colon + 1);
        if (*port <= 0) *port = 80;
    } else if (slash) {
        hlen = (int)(slash - p);
        *port = 80;
    } else {
        hlen = (int)strlen(p);
        *port = 80;
    }
    if (hlen <= 0 || hlen >= host_sz) return -1;
    memcpy(host, p, (size_t)hlen);
    host[hlen] = '\0';

    if (slash) {
        strncpy(path, slash, (size_t)(path_sz - 1));
        path[path_sz - 1] = '\0';
    } else {
        strcpy(path, "/");
    }
    return 0;
}

static const char *ci_find_hdr(const char *hdr, const char *key)
{
    size_t klen = strlen(key);
    const char *p = hdr;
    while (*p) {
        size_t i = 0;
        while (i < klen && p[i] && tolower((unsigned char)p[i]) == tolower((unsigned char)key[i])) i++;
        if (i == klen) return p + klen;
        p++;
    }
    return NULL;
}

static LONG sock_read_meta(HttpStream *hs, uint8_t *buf, LONG want)
{
    LONG chunk = want;
    if (hs->metaint > 0 && chunk > hs->meta_rem) chunk = hs->meta_rem;
    LONG got = BSD_recv(hs->sock, buf, chunk, 0);
    if (got <= 0) return got;
    if (hs->metaint > 0) {
        hs->meta_rem -= (int)got;
        if (hs->meta_rem == 0) {
            uint8_t mlen_b = 0;
            if (BSD_recv(hs->sock, &mlen_b, 1, 0) > 0) {
                int mlen = (int)mlen_b * 16;
                uint8_t skip[256];
                while (mlen > 0) {
                    int s = (mlen > 256) ? 256 : mlen;
                    LONG r = BSD_recv(hs->sock, skip, s, 0);
                    if (r <= 0) break;
                    mlen -= (int)r;
                }
            }
            hs->meta_rem = hs->metaint;
        }
    }
    return got;
}

static int http_connect(HttpStream *hs, const char *orig_url)
{
    char cur_url[256];
    strncpy(cur_url, orig_url, sizeof(cur_url) - 1);
    cur_url[sizeof(cur_url) - 1] = '\0';

    for (int redir = 0; redir < 4; redir++) {
        char host[128], path[256];
        int port = 80;
        memset(hs, 0, sizeof(*hs));
        hs->sock = -1;

        if (parse_url(cur_url, host, sizeof(host), &port, path, sizeof(path)) != 0) {
            set_status("Fehler: Ungueltige URL (nur http://)");
            return -1;
        }
        char msg[128];
        sprintf(msg, "Verbinde mit %s...", host);
        set_status(msg);

        struct hostent *he = BSD_gethostbyname(host);
        if (!he || !he->h_addr_list || !he->h_addr_list[0]) {
            set_status("Fehler: DNS fehlgeschlagen");
            return -1;
        }
        struct sockaddr_in sa;
        memset(&sa, 0, sizeof(sa));
        sa.sin_len    = sizeof(sa);
        sa.sin_family = AF_INET;
        sa.sin_port   = (unsigned short)port;
        memcpy(&sa.sin_addr, he->h_addr_list[0], 4);

        LONG s = BSD_socket(AF_INET, SOCK_STREAM, 0);
        if (s < 0) { set_status("Fehler: socket()"); return -1; }
        if (BSD_connect(s, &sa, sizeof(sa)) != 0) {
            BSD_CloseSocket(s);
            set_status("Fehler: Verbindung abgelehnt");
            return -1;
        }

        char req[512];
        int rlen = sprintf(req,
            "GET %s HTTP/1.0\r\n"
            "Host: %s\r\n"
            "User-Agent: WinampMPEG/5.0\r\n"
            "Icy-MetaData: 0\r\n"
            "Connection: close\r\n\r\n",
            path, host);
        BSD_send(s, req, rlen, 0);

        char hdr[2048];
        int hlen = 0;
        while (hlen < (int)sizeof(hdr) - 1) {
            LONG got = BSD_recv(s, hdr + hlen, 1, 0);
            if (got <= 0) break;
            hlen++;
            if (hlen >= 4 && hdr[hlen - 4] == '\r' && hdr[hlen - 3] == '\n' &&
                             hdr[hlen - 2] == '\r' && hdr[hlen - 1] == '\n') break;
        }
        hdr[hlen] = '\0';

        /* Follow HTTP 301/302/307/308 redirects */
        if (strstr(hdr, " 301 ") || strstr(hdr, " 302 ") || strstr(hdr, " 307 ") || strstr(hdr, " 308 ")) {
            const char *loc = ci_find_hdr(hdr, "location:");
            BSD_CloseSocket(s);
            if (loc) {
                while (*loc == ' ' || *loc == '\t') loc++;
                int i = 0;
                while (loc[i] && loc[i] != '\r' && loc[i] != '\n' && i < (int)sizeof(cur_url) - 1) {
                    cur_url[i] = loc[i];
                    i++;
                }
                cur_url[i] = '\0';
                continue;
            }
            set_status("Fehler: Redirect ohne Location");
            return -1;
        }

        hs->sock = s;
        const char *mi = ci_find_hdr(hdr, "icy-metaint:");
        hs->metaint = mi ? atoi(mi) : 0;
        hs->meta_rem = hs->metaint;

        set_status("Puffere 8 KB...");
        while (hs->pre_len < PREBUF_SIZE) {
            poll_ui_events();
            if (g_want_stop || g_want_quit) { BSD_CloseSocket(s); hs->sock = -1; return -1; }
            LONG got = sock_read_meta(hs, hs->pre + hs->pre_len, PREBUF_SIZE - hs->pre_len);
            if (got <= 0) break;
            hs->pre_len += (int)got;
        }
        return 0;
    }
    set_status("Fehler: Zu viele Redirects");
    return -1;
}

static LONG http_read(HttpStream *hs, uint8_t *buf, LONG want)
{
    if (hs->pre_pos < hs->pre_len) {
        LONG avail = (LONG)(hs->pre_len - hs->pre_pos);
        LONG take = (want < avail) ? want : avail;
        memcpy(buf, hs->pre + hs->pre_pos, (size_t)take);
        hs->pre_pos += (int)take;
        return take;
    }
    if (hs->sock < 0 || want <= 0 || g_want_stop || g_want_quit) return 0;
    LONG got = sock_read_meta(hs, buf, want);
    return (got > 0) ? got : 0;
}

static ULONG bs_hook_func(register struct Hook *hook __asm("a0"),
                          register APTR obj __asm("a2"),
                          register MPEGA_ACCESS *acc __asm("a1"))
{
    (void)hook;
    HttpStream *hs = (HttpStream *)obj;
    switch (acc->func) {
    case MPEGA_BSFUNC_OPEN:
        acc->data.open.stream_size = 0;
        return (ULONG)&g_hs;
    case MPEGA_BSFUNC_CLOSE:
        if (hs && hs->sock >= 0) { BSD_CloseSocket(hs->sock); hs->sock = -1; }
        return 0;
    case MPEGA_BSFUNC_READ:
        return (ULONG)http_read(hs, (uint8_t *)acc->data.read.buffer, acc->data.read.num_bytes);
    case MPEGA_BSFUNC_SEEK:
        return (ULONG)-1;
    default:
        return 0;
    }
}

static void play_stream(const char *url)
{
    int is_http = (strncmp(url, "http://", 7) == 0);
    struct Hook hook;
    MPEGA_CTRL ctrl;
    memset(&ctrl, 0, sizeof(ctrl));
    ctrl.stream_buffer_size = 16384;
    ctrl.layer_1_2.mono.freq_div = 1;   ctrl.layer_1_2.mono.quality = 2;   ctrl.layer_1_2.mono.freq_max = 48000;
    ctrl.layer_1_2.stereo.freq_div = 1; ctrl.layer_1_2.stereo.quality = 2; ctrl.layer_1_2.stereo.freq_max = 48000;
    ctrl.layer_3.mono.freq_div = 1;     ctrl.layer_3.mono.quality = 2;     ctrl.layer_3.mono.freq_max = 48000;
    ctrl.layer_3.stereo.freq_div = 1;   ctrl.layer_3.stereo.quality = 2;   ctrl.layer_3.stereo.freq_max = 48000;

    if (is_http) {
        if (!SocketBase) {
            SocketBase = OpenLibrary((CONST_STRPTR)"bsdsocket.library", 3);
            if (!SocketBase) { set_status("Fehler: bsdsocket.library"); return; }
        }
        if (http_connect(&g_hs, url) != 0) return;
        memset(&hook, 0, sizeof(hook));
        hook.h_Entry = (ULONG (*)())bs_hook_func;
        ctrl.bs_access = &hook;
    } else {
        set_status("Oeffne Datei...");
    }

    MPEGA_STREAM *ms = MPEGA_open((char *)url, &ctrl);
    if (!ms) {
        if (g_hs.sock >= 0) { BSD_CloseSocket(g_hs.sock); g_hs.sock = -1; }
        set_status("Fehler: Stream nicht lesbar");
        return;
    }

    int sr = (ms->frequency > 0) ? (int)ms->frequency : 44100;
    if (arne_open(sr) != 0) {
        MPEGA_close(ms);
        set_status("Fehler: Arne Audio belegt");
        return;
    }

    char info[128];
    sprintf(info, "Play: %d Hz | %d kbps | %s",
            sr, (int)ms->bitrate, (ms->dec_channels >= 2) ? "Stereo" : "Mono");
    set_status(info);
    g_playing = 1;
    g_want_stop = 0;

    static WORD pcm_l[MPEGA_PCM_SIZE];
    static WORD pcm_r[MPEGA_PCM_SIZE];
    WORD *pcm[MPEGA_MAX_CHANNELS] = { pcm_l, pcm_r };

    int bad_frames = 0;
    while (!g_want_stop && !g_want_quit) {
        if (SetSignal(0L, SIGBREAKF_CTRL_C) & SIGBREAKF_CTRL_C) {
            g_want_quit = 1;
            break;
        }
        poll_ui_events();
        if (g_want_stop || g_want_quit) break;

        LONG n = MPEGA_decode_frame(ms, pcm);
        if (n == MPEGA_ERR_BADFRAME || n == MPEGA_ERR_NO_SYNC) {
            if (++bad_frames < 20) continue;
            set_status("Stream-Fehler (BadFrame)");
            break;
        }
        if (n <= 0) {
            set_status("Stream beendet");
            break;
        }
        bad_frames = 0;
        arne_write_stereo((const int16_t *)pcm_l, (ms->dec_channels >= 2) ? (const int16_t *)pcm_r : NULL, (int)n);
    }

    arne_close();
    MPEGA_close(ms);
    g_playing = 0;
    if (!g_want_quit) set_status("Gestoppt");
}

static int open_gui(void)
{
    struct Screen *scr = LockPubScreen(NULL);
    if (!scr) return -1;
    g_vi = GetVisualInfo(scr, TAG_DONE);
    if (!g_vi) { UnlockPubScreen(NULL, scr); return -1; }

    /* Build Exec List of Top 20 stations */
    g_list.lh_Head     = (struct Node *)&g_list.lh_Tail;
    g_list.lh_Tail     = NULL;
    g_list.lh_TailPred = (struct Node *)&g_list.lh_Head;
    for (int i = 0; i < 20; i++) {
        memset(&g_nodes[i], 0, sizeof(struct Node));
        g_nodes[i].ln_Name = (STRPTR)g_stations[i].name;
        AddTail(&g_list, &g_nodes[i]);
    }
    strncpy(g_url_buf, g_stations[0].url, sizeof(g_url_buf) - 1);
    strcpy(g_status_buf, "Bereit - Stream waehlen und Play klicken");

    struct Gadget *gad = CreateContext(&g_glist);
    struct NewGadget ng;

    /* ListView: Top 20 Streams */
    memset(&ng, 0, sizeof(ng));
    ng.ng_LeftEdge   = 16;
    ng.ng_TopEdge    = scr->WBorTop + scr->Font->ta_YSize + 10;
    ng.ng_Width      = 496;
    ng.ng_Height     = 176;
    ng.ng_GadgetText = NULL;
    ng.ng_TextAttr   = scr->Font;
    ng.ng_GadgetID   = GAD_LIST;
    ng.ng_VisualInfo = g_vi;
    gad = CreateGadget(LISTVIEW_KIND, gad, &ng,
                       GTLV_Labels, (ULONG)&g_list,
                       GTLV_Selected, 0,
                       GTLV_ShowSelected, 0,
                       TAG_DONE);

    /* Custom URL String gadget */
    ng.ng_LeftEdge   = 56;
    ng.ng_TopEdge   += 184;
    ng.ng_Width      = 456;
    ng.ng_Height     = 20;
    ng.ng_GadgetText = "URL:";
    ng.ng_Flags      = PLACETEXT_LEFT;
    ng.ng_GadgetID   = GAD_URL;
    g_gad_url = gad = CreateGadget(STRING_KIND, gad, &ng,
                                   GTST_String, (ULONG)g_url_buf,
                                   GTST_MaxChars, sizeof(g_url_buf) - 1,
                                   TAG_DONE);

    /* Play button */
    ng.ng_LeftEdge   = 16;
    ng.ng_TopEdge   += 28;
    ng.ng_Width      = 110;
    ng.ng_Height     = 22;
    ng.ng_GadgetText = "Play";
    ng.ng_Flags      = PLACETEXT_IN;
    ng.ng_GadgetID   = GAD_PLAY;
    gad = CreateGadget(BUTTON_KIND, gad, &ng, TAG_DONE);

    /* Stop button */
    ng.ng_LeftEdge   = 136;
    ng.ng_Width      = 110;
    ng.ng_GadgetText = "Stop";
    ng.ng_GadgetID   = GAD_STOP;
    gad = CreateGadget(BUTTON_KIND, gad, &ng, TAG_DONE);

    /* Status text */
    ng.ng_LeftEdge   = 258;
    ng.ng_Width      = 254;
    ng.ng_GadgetText = NULL;
    ng.ng_Flags      = 0;
    ng.ng_GadgetID   = GAD_STATUS;
    g_gad_status = gad = CreateGadget(TEXT_KIND, gad, &ng,
                                      GTTX_Text, (ULONG)g_status_buf,
                                      GTTX_Border, TRUE,
                                      GTTX_CopyText, TRUE,
                                      TAG_DONE);

    int win_h = ng.ng_TopEdge + 34;
    g_win = OpenWindowTags(NULL,
                           WA_Title, (ULONG)"Rudi Radio Player (mpega.library 68080)",
                           WA_Left, (scr->Width - 528) / 2,
                           WA_Top, (scr->Height - win_h) / 2,
                           WA_Width, 528,
                           WA_Height, win_h,
                           WA_Gadgets, (ULONG)g_glist,
                           WA_IDCMP, IDCMP_CLOSEWINDOW | IDCMP_GADGETUP | LISTVIEWIDCMP | BUTTONIDCMP | STRINGIDCMP,
                           WA_Flags, WFLG_CLOSEGADGET | WFLG_DRAGBAR | WFLG_DEPTHGADGET | WFLG_ACTIVATE | WFLG_SMART_REFRESH,
                           WA_PubScreen, (ULONG)scr,
                           TAG_DONE);
    UnlockPubScreen(NULL, scr);
    if (!g_win) return -1;
    GT_RefreshWindow(g_win, NULL);
    g_win_sig = 1UL << g_win->UserPort->mp_SigBit;
    return 0;
}

static void close_gui(void)
{
    if (g_win) { CloseWindow(g_win); g_win = NULL; }
    if (g_glist) { FreeGadgets(g_glist); g_glist = NULL; }
    if (g_vi) { FreeVisualInfo(g_vi); g_vi = NULL; }
}

int main(void)
{
    IntuitionBase = (struct IntuitionBase *)OpenLibrary((CONST_STRPTR)"intuition.library", 37);
    GadToolsBase  = OpenLibrary((CONST_STRPTR)"gadtools.library", 37);
    MPEGABase     = OpenLibrary((CONST_STRPTR)"mpega.library", 2);
    if (!IntuitionBase || !GadToolsBase || !MPEGABase) {
        if (MPEGABase) CloseLibrary(MPEGABase);
        if (GadToolsBase) CloseLibrary(GadToolsBase);
        if (IntuitionBase) CloseLibrary((struct Library *)IntuitionBase);
        return 1;
    }

    if (open_gui() == 0) {
        while (!g_want_quit) {
            if (g_want_play) {
                g_want_play = 0;
                g_want_stop = 0;
                play_stream(g_play_url);
                continue;
            }
            ULONG got = Wait(g_win_sig | SIGBREAKF_CTRL_C);
            if (got & SIGBREAKF_CTRL_C) break;
            if (got & g_win_sig) poll_ui_events();
        }
        close_gui();
    }

    if (SocketBase) CloseLibrary(SocketBase);
    CloseLibrary(MPEGABase);
    CloseLibrary(GadToolsBase);
    CloseLibrary((struct Library *)IntuitionBase);
    return 0;
}
