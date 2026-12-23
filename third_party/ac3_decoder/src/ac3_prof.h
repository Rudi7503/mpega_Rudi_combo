#ifndef AC3_PROF_H
#define AC3_PROF_H

#include <stdint.h>

enum {
    PROF_BITALLOC = 0,
    PROF_COEFF,
    PROF_DOWNMIX,
    PROF_IMDCT,
    PROF_FRAME,
    PROF_COUNT
};

#ifdef AC3_PROFILE
extern uint64_t g_prof_ticks[PROF_COUNT];
extern uint32_t g_prof_calls[PROF_COUNT];
extern uint32_t g_prof_efreq;
uint32_t ac3_prof_now(void);

#define PROF_START(var) uint32_t var = ac3_prof_now()
#define PROF_STOP(id, var) do { \
    g_prof_ticks[id] += (uint32_t)(ac3_prof_now() - (var)); \
    g_prof_calls[id]++; \
} while (0)
#else
#define PROF_START(var) do {} while (0)
#define PROF_STOP(id, var) do {} while (0)
#endif

#endif /* AC3_PROF_H */
