# Übergabe-Protokoll: `mpega.library` v2.6 (68080 Combo) & `ac3_decoder`

Stand: **19.12.2026** | Hardware: **Apollo A6000 (Vampire V4, 68080 + AMMX + EMAC + FPU, `192.168.178.51:7846`)**  
Status A6000: **ausgeschaltet (`V4 ist stromlos`)**

---

## 1. Überblick & Drop-In-Stand (`mpega.library` v2.6)

Die kombinierte AmigaOS-Library **`mpega.library` v2.6** (`mpega_Rudi.library` ist eine byte-identische Kopie) erkennt und decodiert **4 Audio-Formate automatisch**:
- **MP3 / MP2** (ID3v2-Skip, 68080 EMAC/AMMX)
- **AAC-LC (ADTS)** (`faad2` Fixed-Point + 68080 EMAC/AMMX)
- **Ogg-Opus** (`libopus` Fixed-Point + 68080 ASM, Tail-Duration-Scan, echtes `MPEGA_seek` mit binärer Suche + `OPUS_RESET_STATE` + 4-Frame Pre-Roll)
- **AC-3 / Dolby Digital (Raw `0x0B 0x77`)** (`liba52` Fixed-Point + 68080 EMAC/AMMX, 2.0 & 5.1 → 2.0 Stereo-Downmix, 3 Blöcke = 768 Samples pro `MPEGA_decode_frame`, CBR-Dauer & `MPEGA_seek`)

### Verifizierte Messwerte auf dem Apollo A6000 (`mpega.library v2.6`, alle 7 Tests `returncode 0`)

| Format / Test | Kanäle (`in → out`) | Frequenz | Dauer / Position | Laufzeit | Echtzeit |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **MP3 (`test_mp3.mp3`)** | `2 → 2` | `44100 Hz` | `12881 ms` | `1100 ms` | **`11.71x`** |
| **AAC (`sample12.aac`)** | `2 → 2` | `44100 Hz` | `14992 ms` | `1560 ms` | **`8.20x`** |
| **Opus (`bench_test.opus`)** | `2 → 2` | `48000 Hz` | `52690 ms` | `14960 ms` | **`2.72x`** |
| **Opus Seek `20000 ms`** | `2 → 2` | `48000 Hz` | `ret=0, time=20000 ms` | `9420 ms` | **`2.73x`** |
| **AC-3 2.0 (`test_2.0.ac3`)** | `2 → 2` | `48000 Hz` | `30016 ms` | `2800 ms` | **`10.72x`** |
| **AC-3 5.1 → 2.0 (`test_5.1.ac3`)** | `6 → 2` | `48000 Hz` | `30016 ms` | `4400 ms` | **`6.82x`** |
| **AC-3 5.1 Seek `15000 ms`** | `6 → 2` | `48000 Hz` | `ret=0, time=15000 ms` (`15008 ms` Rest) | `2180 ms` | **`6.88x`** |

---

## 2. AC-3 Optimierungsverlauf (Standalone `ac3_decoder`, 30.016 ms Audio @ 48 kHz)

| Version | AC-3 2.0 (192 kbps) | AC-3 5.1 → 2.0 (448 kbps) | `imdct` (2.0 / 5.1) | Korrelation (`test_2.0.ac3`) |
| :--- | ---: | ---: | ---: | ---: |
| **Baseline C (3× MUL)** | `9439 ms` (**3.18x**) | `11932 ms` (**2.52x**) | — | `1.000000` (`max_diff=1`) |
| **`muls.l` MUL/MUL_L** | `4910 ms` (**6.11x**) | `7390 ms` (**4.06x**) | `2976 / 2862 ms` | — |
| **EMAC `pre/post/pass` + reg-BS C** | `3716 ms` (**8.08x**) | `5987 ms` (**5.01x**) | `1877 / 1742 ms` | `1.000000` (`max_diff=1`) |
| **Voll-ASM `imdct512` + ASM `coeff_get`** | `3479 ms` (**8.63x**) | `5170 ms` (**5.81x**) | `1822 / 1713 ms` | `1.000000` (`max_diff=1`) |
| **+ ASM `coupling`/`mix32`/`rematrix`/`pcm`** | `3350 ms` (**8.96x**) | `5075 ms` (**5.91x**) | `1809 / 1708 ms` | `1.000000` (`max_diff=1`) |
| **+ ASM `bit_allocate_band` + `parse_exponents`** | `3294 ms` (**9.11x**) | `4883 ms` (**6.15x**) | `1872 / 1723 ms` | `1.000000` (`max_diff=1`) |
| **+ Laufende Pointer + Burst `coeff_get` (EMAC HQ)** | `3256 ms` (**9.22x**) | `4825 ms` (**6.22x**) | `1716 / 1587 ms` | `1.000000` (`max_diff=1`) |
| **AMMX `ifft128` (`pre` EMAC)** | `2953 ms` (**10.16x**) | `4550 ms` (**6.60x**) | `1460 / 1335 ms` | `0.999996` (`max_diff=145`) |
| **AMMX Fused (`pre` + `ifft128` AMMX)** | `2824 ms` (**10.63x**) | `4407 ms` (**6.81x**) | `1420 / 1262 ms` | `0.999928` (`max_diff=363`) |
| **AMMX Full (`pre` + `ifft128` + `post` AMMX)** | **`2703 ms` (11.10x)** | **`4283 ms` (7.01x)** | **`1256 / 1136 ms`** | **`0.999928` (`max_diff=371`)** |
| **+ `-(aN)` Pre-Decrement Cleanup (`b0d789b`)** | `2711 ms` (**11.07x**) | `4289 ms` (**7.00x**) | `1322 / 1163 ms` *(prof)* | `0.999928` (`max_diff=371`) |

### AC-3 68080-ASM-Module (`D:\programmier_ordner\Apollocrossdev_windows\ac3_decoder\src\`)
- `ac3_imdct_mac.s` (**2.146 B**): komplette `imdct_512` & `imdct_256` inkl. `ifft128/64/32/16/8/4/2` in EMAC (Referenz HQ, `corr=1.000000`)
- `ac3_ifft_ammx.s` (**2.292 B**): `ac3_imdct512_full_ammx` (`scan` + `pack` + 4-wide AMMX `pre` + DIF `2×4×4×4` `ifft128` mit `BFLYw`/`pmulh` + AMMX `post` + exaktes EMAC-Window/Overlap)
- `ac3_coeff_asm.s` (**2.446 B**): `ac3_coeff_get_asm` + `ac3_coeff_get_coupling_asm` (registerresidenter Bitstream `a3/d6/d7`, Batch-Zero, 3×-/2×-Burst-Emit für `q1`/`q2`/`q4`)
- `ac3_ba_exp_asm.s` (**570 B**): `ac3_parse_exponents_asm` + `ac3_bit_allocate_band_asm`
- `ac3_misc_asm.s` (**246 B**): `ac3_mix32to2_asm`, `ac3_mix32toS_asm`, `ac3_rematrix_band_asm`, `ac3_q30_to_s16_stereo_asm`

---

## 3. Was funktioniert hat vs. was NICHT funktioniert hat

### Funktioniert (behalten)
- **Natives 68080 `muls.l` (32×32→64)** statt `liba52`-3×-MUL-C-Makro (**1.92×** auf 2.0 / **1.61×** auf 5.1).
- **Laufende Pointer** in `imdct512` `.post_loop` statt 4× `i = 63 - d7` (**−156 ms / −136 ms**).
- **Batch-Zero + 3×-/2×-Burst-Emit** für `q1`/`q2`/`q4` in `ac3_coeff_asm.s` (**−218 ms** bei AMMX 2.0, **−119 ms** bei 5.1).
- **Fusioniertes AMMX `pre` + `ifft128` + `post`** (`BFLYw` `$fe09,$8c1d/$8e1d` + `pmulh` + `paddw`/`psubw`, `1024 B` SoA-Workspace komplett im L1-D-Cache).
- **`-(aN)`-Pre-Dekrement** für Rückwärts-Pointer in `ac3_imdct_mac.s`, `ac3_ifft_ammx.s` und `aac_cfft_ammx.s` (kompakterer Code, gleiches Ergebnis; auf der superskalaren 68080-Pipeline geschwindigkeitsneutral ±6–8 ms).
- **`MathIeeeDoubBasBase` / `MathIeeeDoubTransBase` / `MathIeeeSingBasBase`** in `LibInit()` öffnen + `imdct.combo.o` mit **`-m68881`** kompilieren (behebt den Crash/Timeout in `a52_imdct_init()` beim Start von AC-3 innerhalb von `mpega.library`).

### Nicht funktioniert (zurückgerollt — nicht wiederholen!)
- **Indirekte Sprungtabelle (`jmp (pc,d1.w)`) in `ac3_coeff_asm.s`:** langsamer (+28 ms / +97 ms), weil die 68080-Branch-Prediction direkte `cmp.b`/`beq.s` besser trifft.
- **Datenabhängige Zero-Skip- / Vorzeichen-Sprünge (`tst.w d0; beq.s / bpl.s`) in `EMIT_ONE` / `EMIT_Q1`:** langsamer (+31 ms / +141 ms), weil zufällige Audio-Vorzeichen Pipeline-Flushes auslösen, während `muls.l` stark gepipelined ist.
- **Unterschiedliche FPU-ABIs in der Shared Library:** `imdct.ammx.o` ohne `-m68881` gegen `mpega.library` mit `-m68881` gelinkt führt zu falschen `double`-Übergaben bei `_sin`/`_cos`/`_sqrt` (`fp0` vs. `d0:d1`).

### Addressing-Mode-Audit vor Bereinigung
- `mp3_decoder`: `(aN)+=339`, `-(aN)=45`, `(aN,dM)=62`, `addq/subq aN=15`
- `aac_decoder`: `(aN)+=220`, `-(aN)=0` → `aac_cfft_ammx.s` auf `-(aN)`/`(a0)+` umgestellt
- `ac3_decoder`: `(aN)+=188`, `-(aN)=0` → `ac3_imdct_mac.s` & `ac3_ifft_ammx.s` auf `-(aN)` umgestellt
- `opus_decoder`: `(aN)+=31`, `-(aN)=9`, `(aN,dM)=58` (Rückwärts-Pointer dort ist 8B-Paar)

### Realistische Speed-Grenze für AC-3 auf einem 68080-Kern
- Aktuelle Profiling-Anteile (**AMMX Full**, `ac3_bench_ammx_prof`):
  - **2.0 (`2711 ms` real):** `imdct` `1322 ms`, `coeff_get` `1255 ms`, `bit_alloc` `291 ms`, `downmix` `127 ms`, `frame` `26 ms`
  - **5.1 (`4289 ms` real):** `coeff_get` `2452 ms` (**#1**), `imdct` `1163 ms`, `bit_alloc` `545 ms`, `downmix` `222 ms`, `frame` `29 ms`
- Ein weiteres 3×-Ziel (~32x 2.0 / ~20x 5.1) ist auf einem Kern nicht realistisch, da `coeff_get` + `bit_alloc` + `downmix` allein schon >1.7 s (2.0) bzw. >3.2 s (5.1) beanspruchen.

---

## 4. Build, Test & Backups

### Build-Befehle (WSL)
```bash
# AC-3 Standalone (EMAC HQ + AMMX Full + Profiling)
cd /mnt/d/programmier_ordner/Apollocrossdev_windows/ac3_decoder && make -j4 ac3_bench ac3_bench_ammx ac3_bench_ammx_prof

# Kombinierte Drop-In mpega.library v2.6
cd /mnt/d/programmier_ordner/Apollocrossdev_windows/mpega_rudi_combo && make -j4
```

### A6000-Hardwaretests (Windows PowerShell)
```powershell
python D:\programmier_ordner\Apollocrossdev_windows\ac3_decoder\test_ac3_a6000.py
python D:\programmier_ordner\Apollocrossdev_windows\mpega_rudi_combo\test_combo_a6000.py
```
*(Beide Skripte schalten den A6000 per `a6000-relay.py` ein, löschen `RAM:`-Tempdateien und schalten in `finally:` sauber wieder aus. `AMIGA_TOKEN` niemals ausgeben.)*

### Private GitHub-Repositories (niemals öffentlich pushen!)
- `https://github.com/Rudi7503/mpega_Rudi_combo` (`main` @ `0e9346f` + dieses Protokoll)
- `https://github.com/Rudi7503/ac3_Rudi` (`main` @ `b0d789b`, enthält `liba52_68080.patch` + alle `.s`-Quellen)
- `https://github.com/Rudi7503/aac_Rudi` (`main` @ `eca3edc`)
- `https://github.com/Rudi7503/opus_Rudi` (`main` @ `da02129`)

### Google Drive Backups (aktueller Stand: v2.6 nach `-(aN)`-Relink)
- `mpega_Rudi.library` — ID `1iPgaFH5bKtxz4AkB7Qb6BDcbsktENoCl`
- `mpega.library` — ID `1LshGr-wcFNTZSsbMwWUjTyVF_4XzprtY`

---

## 5. Sinnvolle nächste Schritte
1. **Echten Amiga-Player testen** (z. B. AmigaAMP / SongPlayer mit `LIBS:mpega.library` v2.6 für MP3, AAC, Opus und AC-3 inkl. Live-Seeking & Hörtest).
2. **DVD-`.vob`/MPEG-PS-Demuxer** ergänzen, falls AC-3 direkt aus `.vob`-Dateien (Private Stream `0xBD`, Substream `0x80–0x87`) abgespielt werden soll.
3. **Optional EMAC-HQ-Umschaltung** für AC-3 in `mpega.library`, falls `corr=1.000000` (`max_diff=1`, 9.01x / 6.22x) gegenüber AMMX (`corr=0.999928`, 11.07x / 7.00x) bevorzugt wird.
4. **Opus- und MP4/M4A-Optimierungen** (Opus liegt bei `2.72x` — größtes verbliebenes Potenzial unter den 4 Formaten).
