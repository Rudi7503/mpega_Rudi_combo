/*Copyright (c) 2003-2004, Mark Borgerding
  Lots of modifications by Jean-Marc Valin
  Copyright (c) 2005-2007, Xiph.Org Foundation
  Copyright (c) 2008,      Xiph.Org Foundation, CSIRO

  All rights reserved.

  Redistribution and use in source and binary forms, with or without
   modification, are permitted provided that the following conditions are met:

    * Redistributions of source code must retain the above copyright notice,
       this list of conditions and the following disclaimer.
    * Redistributions in binary form must reproduce the above copyright notice,
       this list of conditions and the following disclaimer in the
       documentation and/or other materials provided with the distribution.

  THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
  AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
  IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE
  ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT OWNER OR CONTRIBUTORS BE
  LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR
  CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF
  SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS
  INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN
  CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE)
  ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE
  POSSIBILITY OF SUCH DAMAGE.*/

/* This code is originally from Mark Borgerding's KISS-FFT but has been
   heavily modified to better suit Opus */

#ifndef SKIP_CONFIG_H
#  ifdef HAVE_CONFIG_H
#    include "config.h"
#  endif
#endif

#include "_kiss_fft_guts.h"
#include "arch.h"
#include "os_support.h"
#include "mathops.h"
#include "stack_alloc.h"

/* The guts header contains all the multiplication and addition macros that are defined for
   complex numbers.  It also delares the kf_ internal functions.
*/

static void kf_bfly2(
                     kiss_fft_cpx * Fout,
                     int m,
                     int N
                    )
{
   kiss_fft_cpx * Fout2;
   int i;
   (void)m;
#ifdef CUSTOM_MODES
   if (m==1)
   {
      celt_assert(m==1);
      for (i=0;i<N;i++)
      {
         kiss_fft_cpx t;
         Fout2 = Fout + 1;
         t = *Fout2;
         C_SUB( *Fout2 ,  *Fout , t );
         C_ADDTO( *Fout ,  t );
         Fout += 2;
      }
   } else
#endif
   {
      opus_val16 tw;
      tw = QCONST16(0.7071067812f, 15);
      /* We know that m==4 here because the radix-2 is just after a radix-4 */
      celt_assert(m==4);
      for (i=0;i<N;i++)
      {
         kiss_fft_cpx t;
         Fout2 = Fout + 4;
         t = Fout2[0];
         C_SUB( Fout2[0] ,  Fout[0] , t );
         C_ADDTO( Fout[0] ,  t );

         t.r = S_MUL(ADD32_ovflw(Fout2[1].r, Fout2[1].i), tw);
         t.i = S_MUL(SUB32_ovflw(Fout2[1].i, Fout2[1].r), tw);
         C_SUB( Fout2[1] ,  Fout[1] , t );
         C_ADDTO( Fout[1] ,  t );

         t.r = Fout2[2].i;
         t.i = -Fout2[2].r;
         C_SUB( Fout2[2] ,  Fout[2] , t );
         C_ADDTO( Fout[2] ,  t );

         t.r = S_MUL(SUB32_ovflw(Fout2[3].i, Fout2[3].r), tw);
         t.i = S_MUL(NEG32_ovflw(ADD32_ovflw(Fout2[3].i, Fout2[3].r)), tw);
         C_SUB( Fout2[3] ,  Fout[3] , t );
         C_ADDTO( Fout[3] ,  t );
         Fout += 8;
      }
   }
}

static void kf_bfly4(
                     kiss_fft_cpx * Fout,
                     const size_t fstride,
                     const kiss_fft_state *st,
                     int m,
                     int N,
                     int mm
                    )
{
#if defined(FIXED_POINT) && defined(__AMIGA__)
   extern void opus_kf_bfly4_mac(kiss_fft_cpx *Fout, uint32_t fstride,
                                 const kiss_twiddle_cpx *twiddles,
                                 uint32_t m, uint32_t N, uint32_t mm);
   opus_kf_bfly4_mac(Fout, (uint32_t)fstride, st->twiddles,
                     (uint32_t)m, (uint32_t)N, (uint32_t)mm);
   return;
#else
   int i;

   if (m==1)
   {
      /* Degenerate case where all the twiddles are 1. */
      for (i=0;i<N;i++)
      {
         kiss_fft_cpx scratch0, scratch1;

         C_SUB( scratch0 , *Fout, Fout[2] );
         C_ADDTO(*Fout, Fout[2]);
         C_ADD( scratch1 , Fout[1] , Fout[3] );
         C_SUB( Fout[2], *Fout, scratch1 );
         C_ADDTO( *Fout , scratch1 );
         C_SUB( scratch1 , Fout[1] , Fout[3] );

         Fout[1].r = ADD32_ovflw(scratch0.r, scratch1.i);
         Fout[1].i = SUB32_ovflw(scratch0.i, scratch1.r);
         Fout[3].r = SUB32_ovflw(scratch0.r, scratch1.i);
         Fout[3].i = ADD32_ovflw(scratch0.i, scratch1.r);
         Fout+=4;
      }
   } else {
      int j;
      kiss_fft_cpx scratch[6];
      const kiss_twiddle_cpx *tw1,*tw2,*tw3;
      const int m2=2*m;
      const int m3=3*m;
      kiss_fft_cpx * Fout_beg = Fout;
      for (i=0;i<N;i++)
      {
         Fout = Fout_beg + i*mm;
         tw3 = tw2 = tw1 = st->twiddles;
         /* m is guaranteed to be a multiple of 4. */
         for (j=0;j<m;j++)
         {
            C_MUL(scratch[0],Fout[m] , *tw1 );
            C_MUL(scratch[1],Fout[m2] , *tw2 );
            C_MUL(scratch[2],Fout[m3] , *tw3 );

            C_SUB( scratch[5] , *Fout, scratch[1] );
            C_ADDTO(*Fout, scratch[1]);
            C_ADD( scratch[3] , scratch[0] , scratch[2] );
            C_SUB( scratch[4] , scratch[0] , scratch[2] );
            C_SUB( Fout[m2], *Fout, scratch[3] );
            tw1 += fstride;
            tw2 += fstride*2;
            tw3 += fstride*3;
            C_ADDTO( *Fout , scratch[3] );

            Fout[m].r = ADD32_ovflw(scratch[5].r, scratch[4].i);
            Fout[m].i = SUB32_ovflw(scratch[5].i, scratch[4].r);
            Fout[m3].r = SUB32_ovflw(scratch[5].r, scratch[4].i);
            Fout[m3].i = ADD32_ovflw(scratch[5].i, scratch[4].r);
            ++Fout;
         }
      }
   }
#endif
}


#ifndef RADIX_TWO_ONLY

static void kf_bfly3(
                     kiss_fft_cpx * Fout,
                     const size_t fstride,
                     const kiss_fft_state *st,
                     int m,
                     int N,
                     int mm
                    )
{
   int i;
   size_t k;
   const size_t m2 = 2*m;
   const kiss_twiddle_cpx *tw1,*tw2;
   kiss_fft_cpx scratch[5];
   kiss_twiddle_cpx epi3;

   kiss_fft_cpx * Fout_beg = Fout;
#ifdef FIXED_POINT
   /*epi3.r = -16384;*/ /* Unused */
   epi3.i = -28378;
#else
   epi3 = st->twiddles[fstride*m];
#endif
   for (i=0;i<N;i++)
   {
      Fout = Fout_beg + i*mm;
      tw1=tw2=st->twiddles;
      /* For non-custom modes, m is guaranteed to be a multiple of 4. */
      k=m;
      do {

         C_MUL(scratch[1],Fout[m] , *tw1);
         C_MUL(scratch[2],Fout[m2] , *tw2);

         C_ADD(scratch[3],scratch[1],scratch[2]);
         C_SUB(scratch[0],scratch[1],scratch[2]);
         tw1 += fstride;
         tw2 += fstride*2;

         Fout[m].r = SUB32_ovflw(Fout->r, HALF_OF(scratch[3].r));
         Fout[m].i = SUB32_ovflw(Fout->i, HALF_OF(scratch[3].i));

         C_MULBYSCALAR( scratch[0] , epi3.i );

         C_ADDTO(*Fout,scratch[3]);

         Fout[m2].r = ADD32_ovflw(Fout[m].r, scratch[0].i);
         Fout[m2].i = SUB32_ovflw(Fout[m].i, scratch[0].r);

         Fout[m].r = SUB32_ovflw(Fout[m].r, scratch[0].i);
         Fout[m].i = ADD32_ovflw(Fout[m].i, scratch[0].r);

         ++Fout;
      } while(--k);
   }
}


#ifndef OVERRIDE_kf_bfly5
static void kf_bfly5(
                     kiss_fft_cpx * Fout,
                     const size_t fstride,
                     const kiss_fft_state *st,
                     int m,
                     int N,
                     int mm
                    )
{
   extern void opus_kf_bfly5_mac(kiss_fft_cpx *Fout, unsigned int fstride,
         const kiss_twiddle_cpx *twiddles, unsigned int m, unsigned int N, unsigned int mm);
   opus_kf_bfly5_mac(Fout, (unsigned int)fstride, st->twiddles, (unsigned int)m, (unsigned int)N, (unsigned int)mm);
}
#endif /* OVERRIDE_kf_bfly5 */


#endif


#ifdef CUSTOM_MODES

static
void compute_bitrev_table(
         int Fout,
         opus_int16 *f,
         const size_t fstride,
         int in_stride,
         opus_int16 * factors,
         const kiss_fft_state *st
            )
{
   const int p=*factors++; /* the radix  */
   const int m=*factors++; /* stage's fft length/p */

    /*printf ("fft %d %d %d %d %d %d\n", p*m, m, p, s2, fstride*in_stride, N);*/
   if (m==1)
   {
      int j;
      for (j=0;j<p;j++)
      {
         *f = Fout+j;
         f += fstride*in_stride;
      }
   } else {
      int j;
      for (j=0;j<p;j++)
      {
         compute_bitrev_table( Fout , f, fstride*p, in_stride, factors,st);
         f += fstride*in_stride;
         Fout += m;
      }
   }
}

/*  facbuf is populated by p1,m1,p2,m2, ...
    where
    p[i] * m[i] = m[i-1]
    m0 = n                  */
static
int kf_factor(int n,opus_int16 * facbuf)
{
    int p=4;
    int i;
    int stages=0;
    int nbak = n;

    /*factor out powers of 4, powers of 2, then any remaining primes */
    do {
        while (n % p) {
            switch (p) {
                case 4: p = 2; break;
                case 2: p = 3; break;
                default: p += 2; break;
            }
            if (p>32000 || (opus_int32)p*(opus_int32)p > n)
                p = n;          /* no more factors, skip to end */
        }
        n /= p;
#ifdef RADIX_TWO_ONLY
        if (p!=2 && p != 4)
#else
        if (p>5)
#endif
        {
           return 0;
        }
        facbuf[2*stages] = p;
        if (p==2 && stages > 1)
        {
           facbuf[2*stages] = 4;
           facbuf[2] = 2;
        }
        stages++;
    } while (n > 1);
    n = nbak;
    /* Reverse the order to get the radix 4 at the end, so we can use the
       fast degenerate case. It turns out that reversing the order also
       improves the noise behaviour. */
    for (i=0;i<stages/2;i++)
    {
       int tmp;
       tmp = facbuf[2*i];
       facbuf[2*i] = facbuf[2*(stages-i-1)];
       facbuf[2*(stages-i-1)] = tmp;
    }
    for (i=0;i<stages;i++)
    {
        n /= facbuf[2*i];
        facbuf[2*i+1] = n;
    }
    return 1;
}

static void compute_twiddles(kiss_twiddle_cpx *twiddles, int nfft)
{
   int i;
#ifdef FIXED_POINT
   for (i=0;i<nfft;++i) {
      opus_val32 phase = -i;
      kf_cexp2(twiddles+i, DIV32(SHL32(phase,17),nfft));
   }
#else
   for (i=0;i<nfft;++i) {
      const double pi=3.14159265358979323846264338327;
      double phase = ( -2*pi /nfft ) * i;
      kf_cexp(twiddles+i, phase );
   }
#endif
}

int opus_fft_alloc_arch_c(kiss_fft_state *st) {
   (void)st;
   return 0;
}

/*
 *
 * Allocates all necessary storage space for the fft and ifft.
 * The return value is a contiguous block of memory.  As such,
 * It can be freed with free().
 * */
kiss_fft_state *opus_fft_alloc_twiddles(int nfft,void * mem,size_t * lenmem,
                                        const kiss_fft_state *base, int arch)
{
    kiss_fft_state *st=NULL;
    size_t memneeded = sizeof(struct kiss_fft_state); /* twiddle factors*/

    if ( lenmem==NULL ) {
        st = ( kiss_fft_state*)KISS_FFT_MALLOC( memneeded );
    }else{
        if (mem != NULL && *lenmem >= memneeded)
            st = (kiss_fft_state*)mem;
        *lenmem = memneeded;
    }
    if (st) {
        opus_int16 *bitrev;
        kiss_twiddle_cpx *twiddles;

        st->nfft=nfft;
#ifdef FIXED_POINT
        st->scale_shift = celt_ilog2(st->nfft);
        if (st->nfft == 1<<st->scale_shift)
           st->scale = Q15ONE;
        else
           st->scale = (1073741824+st->nfft/2)/st->nfft>>(15-st->scale_shift);
#else
        st->scale = 1.f/nfft;
#endif
        if (base != NULL)
        {
           st->twiddles = base->twiddles;
           st->shift = 0;
           while (st->shift < 32 && nfft<<st->shift != base->nfft)
              st->shift++;
           if (st->shift>=32)
              goto fail;
        } else {
           st->twiddles = twiddles = (kiss_twiddle_cpx*)KISS_FFT_MALLOC(sizeof(kiss_twiddle_cpx)*nfft);
           compute_twiddles(twiddles, nfft);
           st->shift = -1;
        }
        if (!kf_factor(nfft,st->factors))
        {
           goto fail;
        }

        /* bitrev */
        st->bitrev = bitrev = (opus_int16*)KISS_FFT_MALLOC(sizeof(opus_int16)*nfft);
        if (st->bitrev==NULL)
            goto fail;
        compute_bitrev_table(0, bitrev, 1,1, st->factors,st);

        /* Initialize architecture specific fft parameters */
        if (opus_fft_alloc_arch(st, arch))
            goto fail;
    }
    return st;
fail:
    opus_fft_free(st, arch);
    return NULL;
}

kiss_fft_state *opus_fft_alloc(int nfft,void * mem,size_t * lenmem, int arch)
{
   return opus_fft_alloc_twiddles(nfft, mem, lenmem, NULL, arch);
}

void opus_fft_free_arch_c(kiss_fft_state *st) {
   (void)st;
}

void opus_fft_free(const kiss_fft_state *cfg, int arch)
{
   if (cfg)
   {
      opus_fft_free_arch((kiss_fft_state *)cfg, arch);
      opus_free((opus_int16*)cfg->bitrev);
      if (cfg->shift < 0)
         opus_free((kiss_twiddle_cpx*)cfg->twiddles);
      opus_free((kiss_fft_state*)cfg);
   }
}

#endif /* CUSTOM_MODES */


extern int opus_fft_pack_soa(const int32_t *fout, int16_t *fr, int16_t *fi, uint32_t nfft, uint32_t max_bit);
extern void opus_fft_unpack_soa(const int16_t *fr, const int16_t *fi, int32_t *fout, uint32_t nfft, uint32_t sh);
extern void opus_bfly4_soa_ammx(int16_t *fr, int16_t *fi, const int16_t *tw_packed, uint32_t m, uint32_t N, uint32_t mm);
extern void opus_bfly4_m1_soa(int16_t *fr, int16_t *fi, uint32_t N);
extern void opus_bfly3_soa_ammx(int16_t *fr, int16_t *fi, const int16_t *tw_packed, uint32_t m, uint32_t N, uint32_t mm, const int16_t *epi3_q);
extern void opus_bfly5_soa_ammx(int16_t *fr, int16_t *fi, const int16_t *tw_packed, uint32_t m, uint32_t N, uint32_t mm, const int16_t *y_consts);

typedef struct {
    const kiss_twiddle_cpx *base;
    int fstride, m, radix;
    int16_t tw[8 * 128] __attribute__((aligned(8)));
    int16_t consts[16] __attribute__((aligned(8)));
} TwCacheAny;
static TwCacheAny g_tw_any[24];
static int g_tw_any_cnt = 0;

static const TwCacheAny *get_tw_any(const kiss_twiddle_cpx *base, int fstride, int m, int radix)
{
    int i;
    for (i = 0; i < g_tw_any_cnt; i++) {
        if (g_tw_any[i].radix == radix && g_tw_any[i].base == base && g_tw_any[i].fstride == fstride && g_tw_any[i].m == m)
            return &g_tw_any[i];
    }
    if (g_tw_any_cnt < 24 && m <= 128) {
        TwCacheAny *e = &g_tw_any[g_tw_any_cnt++];
        e->base = base; e->fstride = fstride; e->m = m; e->radix = radix;
        int k;
        for (k = 0; k < radix - 1; k++) {
            int16_t *tr = e->tw + (2 * k) * m;
            int16_t *ti = tr + m;
            const kiss_twiddle_cpx *t = base;
            for (i = 0; i < m; i++) {
                tr[i] = t->r; ti[i] = t->i;
                t += (k + 1) * fstride;
            }
        }
        if (radix == 3) {
            int16_t v = base[fstride * m].i;
            for (i = 0; i < 4; i++) { e->consts[i] = v; e->consts[4 + i] = -32768; }
        } else if (radix == 5) {
            kiss_twiddle_cpx ya = base[fstride * m];
            kiss_twiddle_cpx yb = base[fstride * 2 * m];
            for (i = 0; i < 4; i++) {
                e->consts[i]      = ya.r;
                e->consts[4 + i]  = ya.i;
                e->consts[8 + i]  = yb.r;
                e->consts[12 + i] = yb.i;
            }
        }
        return e;
    }
    return NULL;
}


static int16_t g_soa_fr[512] __attribute__((aligned(8)));
static int16_t g_soa_fi[512] __attribute__((aligned(8)));

/* Lazy cache for packed bf4 twiddles (max 16 unique (st->twiddles, fstride, m) entries) */
typedef struct {
    const kiss_twiddle_cpx *base;
    int fstride;
    int m;
    int16_t tw[6 * 128] __attribute__((aligned(8)));
} TwCacheEntry;

static TwCacheEntry g_tw_cache[16];
static int g_tw_cache_cnt = 0;

static const int16_t *get_tw_packed(const kiss_twiddle_cpx *base, int fstride, int m)
{
    int i;
    for (i = 0; i < g_tw_cache_cnt; i++) {
        if (g_tw_cache[i].base == base && g_tw_cache[i].fstride == fstride && g_tw_cache[i].m == m)
            return g_tw_cache[i].tw;
    }
    if (g_tw_cache_cnt < 16 && m <= 128) {
        TwCacheEntry *e = &g_tw_cache[g_tw_cache_cnt++];
        e->base = base;
        e->fstride = fstride;
        e->m = m;
        int16_t *tw1r = e->tw;
        int16_t *tw1i = tw1r + m;
        int16_t *tw2r = tw1i + m;
        int16_t *tw2i = tw2r + m;
        int16_t *tw3r = tw2i + m;
        int16_t *tw3i = tw3r + m;
        const kiss_twiddle_cpx *t1 = base, *t2 = base, *t3 = base;
        for (i = 0; i < m; i++) {
            tw1r[i] = t1->r; tw1i[i] = t1->i; t1 += fstride;
            tw2r[i] = t2->r; tw2i[i] = t2->i; t2 += 2 * fstride;
            tw3r[i] = t3->r; tw3i[i] = t3->i; t3 += 3 * fstride;
        }
        return e->tw;
    }
    return NULL;
}

static inline int16_t q15_mul(int16_t a, int16_t b)
{
    return (int16_t)(((int32_t)a * (int32_t)b) >> 15);
}

static void bfly2_soa(int16_t *fr, int16_t *fi, int m, int N)
{
    int i, j;
    if (m == 1) {
        for (i = 0; i < N; i++) {
            int16_t t0 = fr[2*i+1], t1 = fi[2*i+1];
            fr[2*i+1] = fr[2*i] - t0; fi[2*i+1] = fi[2*i] - t1;
            fr[2*i]   = fr[2*i] + t0; fi[2*i]   = fi[2*i] + t1;
        }
    } else if (m == 4) {
        int16_t tw = 23170; /* 0.70710678 in Q15 */
        for (i = 0; i < N; i++) {
            int16_t *r0 = fr + 8*i, *i0 = fi + 8*i;
            int16_t *r1 = r0 + 4,   *i1 = i0 + 4;
            int16_t tr, ti;
            tr = r1[0]; ti = i1[0];
            r1[0] = r0[0] - tr; i1[0] = i0[0] - ti;
            r0[0] += tr;        i0[0] += ti;

            tr = q15_mul(r1[1] + i1[1], tw);
            ti = q15_mul(i1[1] - r1[1], tw);
            r1[1] = r0[1] - tr; i1[1] = i0[1] - ti;
            r0[1] += tr;        i0[1] += ti;

            tr = i1[2]; ti = -r1[2];
            r1[2] = r0[2] - tr; i1[2] = i0[2] - ti;
            r0[2] += tr;        i0[2] += ti;

            tr = q15_mul(i1[3] - r1[3], tw);
            ti = q15_mul(-(i1[3] + r1[3]), tw);
            r1[3] = r0[3] - tr; i1[3] = i0[3] - ti;
            r0[3] += tr;        i0[3] += ti;
        }
    } else {
        (void)j;
    }
}

static void bfly3_soa(int16_t *fr, int16_t *fi, int fstride, const kiss_twiddle_cpx *tw, int m, int N, int mm)
{
    int i, k;
    int16_t epi3_i = tw[fstride * m].i;
    for (i = 0; i < N; i++) {
        int16_t *r = fr + i * mm, *im = fi + i * mm;
        const kiss_twiddle_cpx *t1 = tw, *t2 = tw;
        for (k = 0; k < m; k++) {
            int16_t r1 = r[k+m], i1 = im[k+m];
            int16_t r2 = r[k+2*m], i2 = im[k+2*m];
            int16_t s1r = q15_mul(r1, t1->r) - q15_mul(i1, t1->i);
            int16_t s1i = q15_mul(r1, t1->i) + q15_mul(i1, t1->r);
            int16_t s2r = q15_mul(r2, t2->r) - q15_mul(i2, t2->i);
            int16_t s2i = q15_mul(r2, t2->i) + q15_mul(i2, t2->r);
            int16_t s3r = s1r + s2r, s3i = s1i + s2i;
            int16_t s0r = s1r - s2r, s0i = s1i - s2i;
            int16_t m2r = r[k] - (s3r >> 1);
            int16_t m2i = im[k] - (s3i >> 1);
            int16_t er = q15_mul(s0i, epi3_i);
            int16_t ei = q15_mul(s0r, epi3_i);
            r[k]     += s3r; im[k]     += s3i;
            r[k+m]   = m2r - er; im[k+m]   = m2i + ei;
            r[k+2*m] = m2r + er; im[k+2*m] = m2i - ei;
            t1 += fstride;
            t2 += 2 * fstride;
        }
    }
}

static void bfly5_soa(int16_t *fr, int16_t *fi, int fstride, const kiss_twiddle_cpx *tw, int m, int N, int mm)
{
    int i, u;
    kiss_twiddle_cpx ya = tw[fstride * m];
    kiss_twiddle_cpx yb = tw[fstride * 2 * m];
    for (i = 0; i < N; i++) {
        int16_t *r0 = fr + i * mm, *i0 = fi + i * mm;
        for (u = 0; u < m; u++) {
            int16_t s0r = r0[u], s0i = i0[u];
            int16_t r1 = r0[u+m],   i1 = i0[u+m];
            int16_t r2 = r0[u+2*m], i2 = i0[u+2*m];
            int16_t r3 = r0[u+3*m], i3 = i0[u+3*m];
            int16_t r4 = r0[u+4*m], i4 = i0[u+4*m];
            const kiss_twiddle_cpx *t1 = &tw[u*fstride];
            const kiss_twiddle_cpx *t2 = &tw[2*u*fstride];
            const kiss_twiddle_cpx *t3 = &tw[3*u*fstride];
            const kiss_twiddle_cpx *t4 = &tw[4*u*fstride];
            int16_t s1r = q15_mul(r1, t1->r) - q15_mul(i1, t1->i);
            int16_t s1i = q15_mul(r1, t1->i) + q15_mul(i1, t1->r);
            int16_t s2r = q15_mul(r2, t2->r) - q15_mul(i2, t2->i);
            int16_t s2i = q15_mul(r2, t2->i) + q15_mul(i2, t2->r);
            int16_t s3r = q15_mul(r3, t3->r) - q15_mul(i3, t3->i);
            int16_t s3i = q15_mul(r3, t3->i) + q15_mul(i3, t3->r);
            int16_t s4r = q15_mul(r4, t4->r) - q15_mul(i4, t4->i);
            int16_t s4i = q15_mul(r4, t4->i) + q15_mul(i4, t4->r);

            int16_t s7r = s1r + s4r, s7i = s1i + s4i;
            int16_t s10r = s1r - s4r, s10i = s1i - s4i;
            int16_t s8r = s2r + s3r, s8i = s2i + s3i;
            int16_t s9r = s2r - s3r, s9i = s2i - s3i;

            r0[u] = s0r + s7r + s8r;
            i0[u] = s0i + s7i + s8i;

            int16_t s5r = s0r + q15_mul(s7r, ya.r) + q15_mul(s8r, yb.r);
            int16_t s5i = s0i + q15_mul(s7i, ya.r) + q15_mul(s8i, yb.r);
            int16_t s6r =  q15_mul(s10i, ya.i) + q15_mul(s9i, yb.i);
            int16_t s6i = -q15_mul(s10r, ya.i) - q15_mul(s9r, yb.i);

            r0[u+m]   = s5r - s6r; i0[u+m]   = s5i - s6i;
            r0[u+4*m] = s5r + s6r; i0[u+4*m] = s5i + s6i;

            int16_t s11r = s0r + q15_mul(s7r, yb.r) + q15_mul(s8r, ya.r);
            int16_t s11i = s0i + q15_mul(s7i, yb.r) + q15_mul(s8i, ya.r);
            int16_t s12r = -q15_mul(s10i, yb.i) + q15_mul(s9i, ya.i);
            int16_t s12i =  q15_mul(s10r, yb.i) - q15_mul(s9r, ya.i);

            r0[u+2*m] = s11r + s12r; i0[u+2*m] = s11i + s12i;
            r0[u+3*m] = s11r - s12r; i0[u+3*m] = s11i - s12i;
        }
    }
}

void opus_fft_impl(const kiss_fft_state *st,kiss_fft_cpx *fout)
{
    int m2, m;
    int p;
    int L;
    int fstride[MAXFACTORS];
    int i;
    int shift;
    int blk_sh;

    /* Unified 16-bit SoA AMMX path for nfft <= 480 */
    if (st->nfft <= 480) {
        blk_sh = opus_fft_pack_soa((const int32_t *)fout, g_soa_fr, g_soa_fi, (uint32_t)st->nfft, 11);
        if (blk_sh < 0)
            return;

        shift = st->shift>0 ? st->shift : 0;
        fstride[0] = 1;
        L = 0;
        do {
            p = st->factors[2*L];
            m = st->factors[2*L+1];
            fstride[L+1] = fstride[L]*p;
            L++;
        } while (m != 1);
        m = st->factors[2*L-1];
        for (i = L-1; i >= 0; i--) {
            m2 = (i != 0) ? st->factors[2*i-1] : 1;
            switch (st->factors[2*i]) {
            case 2:
                bfly2_soa(g_soa_fr, g_soa_fi, m, fstride[i]);
                break;
            case 4:
                if (m == 1) {
                    opus_bfly4_m1_soa(g_soa_fr, g_soa_fi, (uint32_t)fstride[i]);
                } else {
                    const int16_t *twp = get_tw_packed(st->twiddles, fstride[i] << shift, m);
                    if (twp)
                        opus_bfly4_soa_ammx(g_soa_fr, g_soa_fi, twp, (uint32_t)m, (uint32_t)fstride[i], (uint32_t)m2);
                }
                break;
            case 3:
                if ((m & 3) == 0 && m > 0) {
                    const TwCacheAny *tc = get_tw_any(st->twiddles, fstride[i] << shift, m, 3);
                    if (tc) {
                        opus_bfly3_soa_ammx(g_soa_fr, g_soa_fi, tc->tw, (uint32_t)m, (uint32_t)fstride[i], (uint32_t)m2, tc->consts);
                        break;
                    }
                }
                bfly3_soa(g_soa_fr, g_soa_fi, fstride[i] << shift, st->twiddles, m, fstride[i], m2);
                break;
            case 5:
                if ((m & 3) == 0 && m > 0) {
                    const TwCacheAny *tc = get_tw_any(st->twiddles, fstride[i] << shift, m, 5);
                    if (tc) {
                        opus_bfly5_soa_ammx(g_soa_fr, g_soa_fi, tc->tw, (uint32_t)m, (uint32_t)fstride[i], (uint32_t)m2, tc->consts);
                        break;
                    }
                }
                bfly5_soa(g_soa_fr, g_soa_fi, fstride[i] << shift, st->twiddles, m, fstride[i], m2);
                break;
            }
            m = m2;
        }
        opus_fft_unpack_soa(g_soa_fr, g_soa_fi, (int32_t *)fout, (uint32_t)st->nfft, (uint32_t)blk_sh);
        return;
    }

    shift = st->shift>0 ? st->shift : 0;
    fstride[0] = 1;
    L=0;
    do {
       p = st->factors[2*L];
       m = st->factors[2*L+1];
       fstride[L+1] = fstride[L]*p;
       L++;
    } while(m!=1);
    m = st->factors[2*L-1];
    for (i=L-1;i>=0;i--)
    {
       m2 = (i!=0) ? st->factors[2*i-1] : 1;
       switch (st->factors[2*i])
       {
       case 2: kf_bfly2(fout, m, fstride[i]); break;
       case 4: kf_bfly4(fout,fstride[i]<<shift,st,m, fstride[i], m2); break;
       case 3: kf_bfly3(fout,fstride[i]<<shift,st,m, fstride[i], m2); break;
       case 5: kf_bfly5(fout,fstride[i]<<shift,st,m, fstride[i], m2); break;
       }
       m = m2;
    }
}

void opus_fft_c(const kiss_fft_state *st,const kiss_fft_cpx *fin,kiss_fft_cpx *fout)
{
   int i;
   opus_val16 scale;
#ifdef FIXED_POINT
   /* Allows us to scale with MULT16_32_Q16(), which is faster than
      MULT16_32_Q15() on ARM. */
   int scale_shift = st->scale_shift-1;
#endif
   scale = st->scale;

   celt_assert2 (fin != fout, "In-place FFT not supported");
   /* Bit-reverse the input */
   for (i=0;i<st->nfft;i++)
   {
      kiss_fft_cpx x = fin[i];
      fout[st->bitrev[i]].r = SHR32(MULT16_32_Q16(scale, x.r), scale_shift);
      fout[st->bitrev[i]].i = SHR32(MULT16_32_Q16(scale, x.i), scale_shift);
   }
   opus_fft_impl(st, fout);
}


void opus_ifft_c(const kiss_fft_state *st,const kiss_fft_cpx *fin,kiss_fft_cpx *fout)
{
   int i;
   celt_assert2 (fin != fout, "In-place FFT not supported");
   /* Bit-reverse the input */
   for (i=0;i<st->nfft;i++)
      fout[st->bitrev[i]] = fin[i];
   for (i=0;i<st->nfft;i++)
      fout[i].i = -fout[i].i;
   opus_fft_impl(st, fout);
   for (i=0;i<st->nfft;i++)
      fout[i].i = -fout[i].i;
}
