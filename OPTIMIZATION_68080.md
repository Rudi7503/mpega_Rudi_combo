# Apollo 68080 Optimization & PMU Findings (`mpega.library` v2.7)

All measurements in this document were executed on real **Apollo A6000 (68080 Core 12900)** hardware using:
- **PMU isolation:** `Forbid()` + `Disable()`, warmup + swapped A/B ordering, reading `CCC` (`$809`), `IEP1` (`$80A`), `IEP2` (`$80B`), `IEP3` (`$000C`), `BPC` (`$80C`), `BPW` (`$80D`).
- **Full-song benchmark:** `SWOS_united_Titlesong.mp3` (7697 frames, 201.064 s, 44.1 kHz stereo 128 kbps CBR).
- **Audio quality reference:** `libmpg123 1.32.5` (exact alignment lag = `2257` samples, 1200 frames).

---

## 1. Verified vs. Falsified Apollo 68080 (Core 12900) Hardware Facts

### Micro-Benchmarks (per iteration, net of `M0_BASE` `dbf` loop; `T3/T4/T5/M5/M6` per tap)

| Test | Instruction Sequence | `CCC` | `IEP1` (Anton) | `IEP2` (Bruno) | `IEP3` (Cesar) | `IPC` | Verdict |
|---|---|---:|---:|---:|---:|---:|---|
| `M0_BASE` | empty `dbf` (raw) | `1.22` | `1.16` | `0.01` | `0.00` | `0.96` | Baseline |
| **`M1_QUAD_LOAD`** | `move.l (a3)+,d3; move.l (a3)+,d4` | **`0.99`** | **`2.03`** | **`0.00`** | `0.00` | `2.04` | **CONFIRMED (Fusing):** 1-cycle 64-bit load on Pipe 1 |
| `M2_SPLIT_LOAD` | `move.l (a3)+,d3; move.l 4(a3),d4` | `0.99` | `1.01` | `1.01` | `0.00` | `2.04` | Dual-issue (Pipe 1 + Pipe 2), also 1 cycle |
| **`M3_MACL_1`** | `macl (a0)+,d3,acc0` | `~0` | `0.01` | **`1.03`** | `0.00` | — | **CORRECTED:** `MACL` **can** execute on **Pipe 2**! |
| **`M4_MACL_2`** | `macl (a0)+,d3,acc0; macl (a2)+,d4,acc1` | **`0.99`** | **`1.01`** | **`1.01`** | `0.00` | **`2.04`** | **CORRECTED:** 2× `MACL` execute in **1 cycle** (Pipe 1 ‖ Pipe 2) |
| **`T1_REGMAC2`** | `macl d0,d3,acc0; macl d1,d4,acc1` | **`0.99`** | `1.01` | `1.01` | `0.00` | `2.04` | 2× reg-reg `MACL` in **1 cycle** |
| **`T2_QLOAD_REGMAC`** | `move.l (a3)+,d3; (a3)+,d4; macl d0,d2,acc0` | **`0.99`** | **`2.03`** | **`1.01`** | `0.00` | **`3.07`** | **3 instructions / 1 cycle** (Fused `QLOAD` ‖ reg-reg `MACL`) |
| `M5_16TAP_NOADDA` | 16 taps without `adda.w #504` | `3.44` | `4.41` | `0.14` | `0.00` | `1.32` | Incl. 4× ptr reset + `dbf` (~`3.0` cyc/tap) |
| `M6_16TAP_ADDA` | 16 taps with `adda.w #504` (`a3`/`a4`) | `3.44` | `4.41` | `1.01` | `0.00` | `1.58` | `adda.w` costs **`0.00` extra cycles** on Pipe 2 |
| `DELTA_M6-M5` | Cost of `adda.w #504` per tap | **`0.00`** | **`0.00`** | **`+0.88`** | `0.00` | — | **CONFIRMED:** 14/16 = `0.875` hidden completely in Pipe 2 |
| `M7_MOVEC_SER` | `MOVEC ACC0,d0; MOVEC ACC1,d1` | **`1.99`** | `2.01` | `0.00` | `0.00` | `1.01` | Serial: 1 cycle per `MOVEC` |
| **`M8_MOVEC_INT`** | `MOVEC; movea.l; MOVEC; lea` | **`2.99`** | `3.01` | `1.00` | `0.00` | `1.34` | **FALSIFIED (+1.0 cyc worse):** `movea.l` does not pair with `MOVEC` |
| `M9_SHR_IMM2` | `asr.l #8,d0/d1; asr.l #2,d0/d1` | `2.00` | `2.00` | `2.03` | `0.00` | `2.01` | Dual-issue (2 cycles) |
| **`M10_SHR_REG`** | `asr.l d2,d0; asr.l d2,d1` (`d2=#10`) | **`1.00`** | `1.00` | `1.02` | `0.00` | `2.02` | **CONFIRMED:** saves **1.0 cycle/pair** |
| `M11_CLAMP_4BR` | 4× `cmp.l` + `ble`/`bge` (in-range) | `7.98` | `8.00` | `4.02` | `0.00` | `1.51` | 8 cycles |
| **`M12_CLAMP_FUS1`** | `move+add` ×2 (`FUS-001`) + `or` + `cmp` + `bhi` | **`3.99`** | `5.02` | `2.01` | `0.00` | `1.76` | **CONFIRMED:** saves **4.0 cycles/pair (2× faster)** |

### Notes on SPRs & `EMAC`
- `IEP3` (`$000C`), `BPC` (`$80C`), and `BPW` (`$80D`) consistently reported `0.00` on this A6000 Core 12900 under `Forbid()`/`Disable()`.
- `ACCU 0..3` SPRs (`$81C..$81F`): `MOVEC` (`$4E7A`) reads & auto-clears `ACC0`/`ACC1`; `$4E7B` writes are ignored. Only `ACC0` and `ACC1` are accessible via `$4C01`/`$4C18`/`$4C1A` encodings on this core.

---

## 2. Kernel A/B/C Benchmarks (Bit-Exact `memcmp == 0`, Swapped Order)

### A) Polyphase Synthesis Window (`_mp3_synth_window_v32mac`, 32 samples, 500 calls)

| Variant | `CCC` / call | `IEP1` | `IEP2` | `IPC` | vs. `K_OLD` | Status |
|---|---:|---:|---:|---:|---:|---|
| `K_OLD` (`fe7b8ff`, mirrored + `a3`/`a4`) | `1172.31` | `1416.04` | `404.01` | `1.55` | — | Replaced |
| `K_NEW` (interleaved `MOVEC` + `FUS-001`) | `1064.06` | `1325.04` | `358.00` | `1.58` | `−9.5%` | Superseded by `K_NEW_FIX` |
| `K_SWP_MEM` (SWP `d3:d4`/`d0:d1` mem-MACL) | `1064.51` | `1325.07` | `356.99` | `1.58` | `−9.2%` | Rejected (preload+drain overhead) |
| `W_REGMAC_SWP` (interleaved `D_int` + reg-MACL) | `1470.06` | `1607.03` | `595.00` | `1.50` | **`+25.4%` slower** | **Rejected** (extra loads + 1 extreme-scale rounding diff) |
| **`K_NEW_FIX` (Winner)** | **`1048.06`** | **`1309.05`** | **`374.00`** | **`1.61`** | **`−10.6%`** | **PRODUCTION** (0 mismatches) |

*(What won in `K_NEW_FIX`: Tap 14/15 setup interleaving, serial `MOVEC` with `movea.l`/`lea` moved after `MOVEC`, `asr.l d2`, `FUS-001` 1-branch unsigned range check `((uint32_t)(d0+32768)|(uint32_t)(d1+32768)) <= 0xFFFF`, and hoisted `stride==2` fastpath.)*

### B) DCT32 (`_mp3_filterbank_18_asm`, 18 steps = 1 granule, 200 calls)

| Variant | `CCC` / granule | `IEP1` | `IEP2` | `IPC` | Delta | Status |
|---|---:|---:|---:|---:|---:|---|
| `DCT32_CUR` (single `move.l (a1)+,d3`) | `20160.02` | `19643.08` | `2773.99` | `1.11` | — | Replaced |
| **`DCT32_OPT` (Winner)** | **`18143.45`** | **`19103.08`** | **`2774.00`** | **`1.21`** | **`−10.0%` (`−2016.6` cyc)** | **PRODUCTION** (0 mismatches) |

*(Changes: fused 64-bit Quad-Load `d3:d6` in `.fb_ee`, `.fb_eo`, `.fb_odd` + hoisted `FUS-002` `move.l d4,d2; neg.l d2` before dual-issue `swap`/`clr.w` to eliminate the `ALU→EA` bubble on `(a5,d2.l)`.)*

### C) IMDCT36 (`_mp3_imdct36_all_asm`, 24 active subbands, 200 calls)

| Variant | `CCC` / granule | `IEP1` | `IEP2` | `IPC` | Delta | Status |
|---|---:|---:|---:|---:|---:|---|
| `IMDCT36_CUR` (single `move.l (a1)+,d3`) | `22453.41` | `20109.00` | `2723.97` | `1.01` | — | Replaced |
| **`IMDCT36_OPT` (Winner)** | **`20856.52`** | **`20566.98`** | **`2507.96`** | **`1.11`** | **`−7.1%` (`−1596.9` cyc)** | **PRODUCTION** (0 mismatches) |

*(Changes: fused 64-bit Quad-Load `d3:d1` in `.ia_k_loop` + hoisted `movea.l d5,a1` and `movea.l d2,a1` to eliminate `ALU→EA` bubbles.)*

---

## 3. Complete MP3 HQ (`q=2`) Optimization Progression on A6000

All variants verified on `SWOS_united_Titlesong.mp3` (7697 frames / 201.064 s) vs. `libmpg123 1.32.5`:

| Stage / Implementation | Time (7697 F) | Speed | CPU | SNR | `rms_diff` | `max_diff` | Clips |
|---|---:|---:|---:|---:|---:|---:|---:|
| Scalar `muls.w` (`Q11`) | `43800 ms` | `4.59x` | `21.8%` | `55.97 dB` | — | — | — |
| Dual-MAC v1 (`d3` + `dbf` + `swap`/`clr.w`) | `41960 ms` | `4.79x` | `20.9%` | `64.50 dB` | `5.31` | `65` | `184` |
| Integer `muls.w` 4× (`Q13`) | `39500 ms` | `5.09x` | `19.6%` | `64.34 dB` | — | — | — |
| Dual-MAC v2 (`d3`/`d4` unrolled + `swap`/`clr.w`) | `37740 ms` | `5.33x` | `18.8%` | `64.50 dB` | `5.31` | `65` | `184` |
| 68080 FPU (`fp4..fp7`, linear `D_fpu`) | `36920 ms` | `5.45x` | `18.4%` | `64.50 dB` | `5.31` | `65` | `184` |
| `int32_t V_delay32[2][1024]` + Stack-Tab Dual-MAC (`f64da8d`) | `34540 ms` | `5.82x` | `17.2%` | `64.50 dB` | `5.31` | `65` | `184` |
| Mirrored `V_delay32[2][2048]` + `a3`/`a4` fused (`fe7b8ff`) | `26860 ms` | `7.49x` | `13.4%` | `64.50 dB` | `5.31` | `65` | `184` |
| + Window `K_NEW_FIX` (`3f0d25b`) | `26140 ms` | `7.69x` | `13.0%` | `64.50 dB` | `5.31` | `65` | `184` |
| + `DCT32_OPT` + `IMDCT36_OPT` (`ce060f2`) | `25100 ms` | `8.01x` | `12.5%` | `64.50 dB` | `5.31` | `65` | `184` |
| **+ `IMDCT36_spec` + `FB18_inline` + `mp3_zero_ammx` (Current)** | **`23960 ms`** | **`8.39x`** | **`11.9%`** | **`64.50 dB`** | **`5.31`** | **`65`** | **`184`** |

- **Total HQ speedup:** `43800 ms` → **`23960 ms`** (**`1.83×` faster**, **−45.3%** runtime) at full **`64.50 dB` SNR** (`corr=1.000000`, `>18 kHz: +1.12 dB`).
- For comparison, Aminet `mpega080.lha` v2.6.3 reports `14.3%` CPU (rounded) / `15.7%` CPU (dithered) on Vampire V4 99 MHz.
- **Fast AMMX mode (`q=0/1`)** runs at **`16360 ms` (`12.29x`, `8.1%` CPU, `43.71 dB` SNR)**.

---

## 4. MP3 HQ Stage Profile (`CCC` on A6000, 1500 Frames) & MP2 32-Bit HQ Upgrade

### MP3 HQ (`q=2`) Per-Stage Breakdown (`496.2M` cycles across 1500 frames)
- `synth_hq` (`IMDCT36 + DCT32 + Window`): **`74.8%`** (`371.0M` cycles)
- `dequant + antialias`: **`12.6%`** (`62.4M` cycles)
- `huffman`: **`8.7%`** (`43.0M` cycles)
- `ms_stereo`: **`3.0%`** (`14.7M` cycles)
- `parse + reservoir`: **`1.0%`** (`5.2M` cycles)
- **Negative control (`vasm` scaled-index):** replacing `lsl.l #2,d0; (a2,d0.l)` / `add.l d0,d0; (a3,d0.l)` with `(a2,d0.l*4)` / `(a3,d0.l*2)` in `mp3_dequant_asm.s` / `mp3_huffman_asm.s` broke decoding (`-5.7 dB`) and slowed execution (`26980 ms`); reverted. `mp3_zero_ammx(time_samples_q16, 72)` in `synth_granule_hq` is clean (`64.50 dB`, `25100 ms`).

### MP2 (`SWOS_192.mp2`, 4800 Frames / 125.388 s, 44.1 kHz, 192 kbps) vs. `libmpg123 1.32.5`

| Mode | Time (4800 F) | Speed | CPU | SNR | `corr` | `rms_diff` | `max_diff` | Clips |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| **`q=1` (Fast AMMX, `layer_1_2`)** | **`5320 ms`** | **`23.57x`** | **`4.2%`** | `44.81 dB` | `0.999984` | `51.28` | `253` | `167` |
| **`q=2` (32-Bit HQ, default)** | **`9500 ms`** | **`13.20x`** | **`7.6%`** | **`66.96 dB`** | **`1.000000`** | **`4.01`** | **`53`** | **`306`** |

*(MP2 HQ reuses `synth->mp2.mix_q16` + `mp3_synth_filterbank_18_hq_ctx` (`FB18_inline`) + `mp3_zero_ammx` + register-cached `MP2_READ` across all 4 frame sections + inline `mulu.l` scale; a custom ASM triplet unpack loop was slower than GCC `-O2` C (`10460 ms` vs `10040 ms`) and was discarded.)*

### Round 1 & 2 PMU Kernel Gains (Bit-Exact `memcmp == 0`, A6000)
- **`IMDCT36_spec` (`mp3_imdct_mac.s`):** specialized 6/12/18-tap `i_loop`s eliminating `dbra` + `c_skip` branch → `20696.60` → **`19014.05` cyc/gr** (**−8.1%**, `−1682.55` cyc/gr).
- **`FB18_inline` (`mp3_dct32_mac.s`):** inlined `_mp3_synth_window_v32mac` inside `_mp3_filterbank_18_asm` (eliminating 18× `bsr`/`rts`/5-arg push/`movem.l`) → `37214.87` → **`36663.43` cyc/gr** (**−1.5%**, `−551.44` cyc/gr; benefits both MP3 & MP2).
- **Iterative loop stop:** Round 2 & Round 3 confirmed `< 1%` remaining gain on MP3 HQ (`24060` → `23960 ms`).
