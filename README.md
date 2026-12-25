# mpega.library v2.7 (Apollo 68080 / AMMX)

An Apollo 68080/AMMX-accelerated drop-in replacement for `mpega.library` supporting **MP3**, **MP2**, **AAC / HE-AAC+ (ADTS)**, **Ogg Opus**, **Ogg Vorbis**, and **AC-3 (Dolby Digital)** with automatic header detection.

> **Requirement:** Apollo Vampire V4 / A6000 with **68080 CPU + AMMX** (Apollo Core **≥ 12900**). Will not run on classic 68020/030/040/060 systems without 68080/AMMX.

---

## Performance & Quality (Measured on Apollo A6000)

All measurements run against `LIBS:mpega.library` v2.7 (`706428` B, full samplerate & HQ decoding):

| Codec | Test Stream | Realtime Speed | Quality / Notes |
|---|---|---|---|
| **MP2 (HQ, `q=2`)** | 44.1 kHz, 2ch, 192 kbps | **`13.20x`** | Default HQ (full `Q16` dequant + register-cached bitreader + inlined 32-bit Dual-MAC filterbank, `7.6%` CPU), **`66.96 dB` SNR** vs. `libmpg123 1.32.5`, `corr=1.000000`, `rms_diff=4.01` |
| **MP2 (Fast, `q=0/1`)** | 44.1 kHz, 2ch, 192 kbps | **`23.57x`** | Fast AMMX filterbank (`4.2%` CPU, `44.81 dB` SNR), selectable via `MPEGA_CTRL.layer_1_2.{mono,stereo}.quality` |
| **MP3 (HQ, `q=2`)** | 44.1 kHz, 2ch, 128 kbps | **`8.39x`** | Default HQ (mirrored `V_delay32[2][2048]` + fused Dual-MAC window `K_NEW_FIX` + `IMDCT36_spec` + inlined `FB18`, `11.9%` CPU), **`64.50 dB` SNR** vs. `libmpg123 1.32.5`, `>18 kHz`: `+1.12 dB` |
| **MP3 (Fast, `q=0/1`)** | 44.1 kHz, 2ch, 128 kbps | **`12.29x`** | Fast AMMX path + IMDCT36 L1-norm overflow fix, `43.71 dB` SNR, selectable via `MPEGA_CTRL.layer_3.{mono,stereo}.quality` |
| **AC-3 2.0** | 48 kHz, 2ch, 192 kbps | **`9.50x`** | Fixed-point `liba52` + AMMX/MAC |
| **AAC / HE-AAC+** | 44.1 kHz, 2ch, 111 kbps | **`8.20x`** | FAAD2 + AMMX `BFLYw` 2048 IMDCT & MAC |
| **Ogg Vorbis** | 44.1 kHz, 2ch, 128–160 kbps | **`7.46x` – `7.81x`** | Tremor + AMMX IMDCT (per-stage scaling), **`47.61–48.25 dB` SNR** vs. `libvorbisfile 1.3.7` |
| **AC-3 5.1 → 2.0** | 48 kHz, 6ch→2ch, 448 kbps | **`6.36x` – `6.41x`** | Downmix to stereo + seek verified |
| **Ogg Opus** | 48 kHz, 2ch, 128 kbps | **`3.09x` – `3.11x`** | 4-wide AMMX SoA FFT (`53.54 dB` SNR) + seek verified |

*(Seek verified on Ogg Opus, Ogg Vorbis, and AC-3 5.1.)*

---

## Installation

1. Back up your existing `LIBS:mpega.library` (e.g., to `LIBS:mpega.library.orig`).
2. Copy `mpega.library` from this repository to `LIBS:mpega.library`.
3. Run `Avail FLUSH` or reboot.

### Included Tools
- **`RudiRadio`** (`src/stream_radio.c`) — lightweight native AmigaOS GadTools web-radio player using `mpega.library` and direct Arne DMA output (20 built-in HTTP streams including MP3 and HE-AAC+/SBR, custom URL box, Play/Stop, HTTP 301/302 redirects, ICY metadata stripping).
- **`mpega_test_client`** (`src/mpega_test_client.c`) — CLI benchmark and seek tester (`mpega_test_client LIBS:mpega.library <file> [seek_ms]`).

---

## Key Features & Fixes

- Drop-in `mpega.library` v2 API (`MPEGA_open`, `MPEGA_close`, `MPEGA_decode_frame`, `MPEGA_seek`, `MPEGA_time`, `MPEGA_find_sync`, `MPEGA_scale`).
- **Apollo 68080 task-switch safety:** sets `SR` bit 11 (`ori.w #$0800,sr`) at `LIB_MPEGA_decode_frame` entry so Exec preserves AMMX registers `e0–e23` across task switches for all 6 codecs.
- **IMDCT36 L1-norm shift selection** (`mp3_imdct_ammx.s`): prevents 16-bit AMMX sum wrap-around on loud passages in Fast AMMX mode (`q=0/1`).
- Runtime MP2 & MP3 quality vs. speed selection via `MPEGA_CTRL.layer_1_2.{mono,stereo}.quality` (`0`/`1` = Fast AMMX `23.57x` / `44.81 dB` SNR, `2` = 32-bit HQ `13.20x` / `66.96 dB` SNR) and `MPEGA_CTRL.layer_3.{mono,stereo}.quality` (`0`/`1` = Fast AMMX `12.29x` / `43.71 dB` SNR, `2` = HQ `8.39x` / `11.9%` CPU / `64.50 dB` SNR; preserved across `MPEGA_seek`). See [OPTIMIZATION_68080.md](OPTIMIZATION_68080.md) for real A6000 PMU benchmarks and optimization history.
- Split `synth_granule_hq` and `synth_granule_ammx` into separate `noinline` helpers to minimize stack usage.
- Dynamic `ctrl->stream_buffer_size` allocation (`4 KB – 1 MB`, default `16 KB`).
- MP3 bit-reservoir recovery on mid-stream joins (`main_data_begin > main_len`), fixing garbled live streams (e.g., SomaFM 128 kbps).
- Arbitrary-size Ogg Vorbis/Opus comment header skipping (`ogg_next_packet_skip`), supporting files with large embedded cover art.
- Internal ring buffers for formats outputting > `1152` samples per frame (HE-AAC+/SBR, Opus).

See [COMPATIBILITY.md](COMPATIBILITY.md) for exact behavioral differences compared to the original `mpega.library` v2.4.

---

## Building

Requires ApolloCrossDev (`m68k-amigaos-gcc` 6.50 + `vasmm68k_mot`). **All 6 decoders are now vendored under `third_party/`**, so the repository builds completely from source with zero external directories.

### Full 6-codec build (`mpega.library`)
```bash
make mpega.library
```

### Standalone MP3/MP2-only build (`mpega_mp3only.library`)
```bash
make mp3only
```

### Custom toolchain paths
If your cross-compiler is installed in a different location, override `CC` and `AS`:
```bash
make CC=/path/to/m68k-amigaos-gcc AS=/path/to/vasmm68k_mot mpega.library
```

---

## License

This project statically links **GPLv2** components (**FAAD2**, **liba52**) alongside BSD-licensed codecs (**libopus**, **Xiph Tremor**). Distribution of `mpega.library` is therefore governed by **GPLv2**. See [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md) and `LICENSES/` for full license texts.
