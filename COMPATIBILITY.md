# Kompatibilität & Abweichungen: `mpega.library` v2.7 vs. Original `mpega.library` v2.4

Stand: **2026-12-23** (`mpega 2.7 [68080 MP3+MP2+AAC+Opus+Vorbis+AC3]`, Commit `8128bca`)

Diese Dokumentation listet alle **bekannten, im Code verifizierten Unterschiede** zwischen unserer `mpega.library` v2.7 und der originalen `mpega.library` v2.4 (Stephane Tavenard) sowie daraus mögliche Auswirkungen auf andere AmigaOS-Programme (z. B. AmigaAMP, SongPlayer, Webradio-Player).

---

## 1. Externe API & Datenstrukturen (100 % kompatibel)

- **Library-Funktionen (LVO-Offsets):**
  - `MPEGA_open` (`-30`), `MPEGA_close` (`-36`), `MPEGA_decode_frame` (`-42`), `MPEGA_seek` (`-48`), `MPEGA_time` (`-54`), `MPEGA_find_sync` (`-60`), `MPEGA_scale` (`-66`)
- **`MPEGA_STREAM` & `MPEGA_CTRL`:** Identisches Layout nach `libraries/mpega.h`.
- **PCM-Ausgabe:** Immer `WORD *pcm[2]` (non-interleaved 16-bit signed Big-Endian), `MPEGA_MAX_CHANNELS = 2`, maximal **`MPEGA_PCM_SIZE = 1152` Samples pro Aufruf**.
  - Formate mit größeren internen Frames (HE-AAC+/SBR: `2048` Samples, Opus: bis `5760` Samples) werden intern im Ringpuffer gehalten und in Stücken ≤ `1152` Samples ausgeliefert.

---

## 2. Abweichungen im Buffer- und I/O-Handling

| Bereich | Original `mpega.library` v2.4 | Unsere `mpega.library` v2.7 | Auswirkung auf Programme |
|---|---|---|---|
| **`ctrl->stream_buffer_size`** | Direkt übernommen | **Dynamisch per `AllocVec`** (Default `16384` B bei `<= 0`, Minimum **`4096` B**, Maximum **`1 MB`**). Wert wird an `MPEGA_BSFUNC_OPEN` übergeben und in `ensure_in_buf()` voll genutzt. | Kompatibel für normale Werte (`4 KB – 1 MB`). Werte `< 4 KB` werden auf `4 KB` angehoben; Werte `> 1 MB` auf `1 MB` begrenzt. *(Vor Commit `75376ab` war `in_buf` fest `16384` B.)* |
| **`MPEGA_BSFUNC_READ` liefert `0` oder `< 0` Bytes** | Ein kurzer/temporär leerer Read führt nicht zwingend zum dauerhaften Abbruch. | In `ensure_in_buf()` wird sofort **`ist->eof = 1` (sticky)** gesetzt; jeder weitere Decode gibt `MPEGA_ERR_EOF` (`-1`) zurück. | Bei **Live-Streaming-Playern**, deren Hook bei Netz-Lag kurzzeitig `0` Bytes liefert (statt zu blockieren), bricht die Wiedergabe sofort ab statt zu warten/nachzupuffern. |
| **MP3-Bit-Reservoir (`main_data_begin`)** | Internes Reservoir | `reservoir[8192 + 8]`. Bei `mdb > res_len` (Einstieg mitten im Live-Stream) werden weitere Frames angehängt und bis dahin Stille ausgegeben (gefixt ab v2.6). | Kein Störsound mehr bei Live-Streams mit großem `mdb` (z. B. SomaFM 128k MP3). |
| **Ogg Comment-/Tag-Header** | nicht vorhanden (nur MPEG) | `ogg_next_packet_skip()` überspringt beliebig große `vorbis_comment`- und `OpusTags`-Pakete (z. B. eingebettete Cover-Bilder `> 16 KB`). | Keine Größenbegrenzung für Ogg-Metadaten (gefixt in Commit `8128bca`). |

---

## 3. Abweichungen bei Output-Einstellungen & Metadaten

| Feld / Funktion | Original `mpega.library` v2.4 | Unsere `mpega.library` v2.7 | Auswirkung auf Programme |
|---|---|---|---|
| **`freq_div` (`/2`, `/4`)** | Reduziert Ausgabefrequenz | **Wird ignoriert** — es wird immer in voller Original-Samplerate decodiert (`dec_frequency = frequency`). | Player, die `/2` oder `/4` anfordern (z. B. für langsame CPUs), bekommen trotzdem `44100` / `48000` Hz zurück. |
| **`freq_max`** | Begrenzt Samplerate | **Wird ignoriert** — `dec_frequency` ist immer `frequency`. | Wenn ein Player `dec_frequency` prüft, passt er sich an; wenn er hart `<= freq_max` voraussetzt, könnte die Wiedergabe zu schnell laufen. |
| **`quality` (`LOW`/`MED`/`HIGH`)** | Wählt Qualitätsstufe | **Wird ignoriert** — immer volle Qualität (`dec_quality = 2`). | Keine Nachteile bei der Klangqualität (auf 68080 ohnehin sehr schnell). |
| **`force_mono`** | Mischt Stereo → Mono | Unterstützt (`dec_channels = 1`). | Kompatibel. |
| **`MPEGA_scale(ms, percent)`** | Skaliert PCM-Pegel | Wert wird in `ist->scale_percent` gespeichert, aber in den Decoder-Ausgabepfaden **aktuell nicht auf die PCM-Samples angewendet**. | Programme, die Lautstärke über `MPEGA_scale()` statt über AHI/Paula/Arne regeln, hören keine Pegeländerung. |
| **`ms_duration` & `MPEGA_time()`** | Aus Header/VBR-Tag oder Bitrate | Bei Ogg-Opus/Ogg-Vorbis aus dem letzten Ogg-Granule bestimmt; bei MP3/MP2/AAC/AC-3 aus `stream_size * 8 / bitrate`. | Bei VBR-MP3/AAC ohne exakte Länge kann die angezeigte Restzeit/Dauer leicht abweichen. |
| **`layer` / `norm` bei Nicht-MPEG-Codecs** | nur MPEG Layer I/II/III | Für AAC, Opus, Vorbis und AC-3 wird `norm = 1`, `layer = 3` gemeldet. | Reine Anzeige-/Kompatibilitätskonvention für alte Amiga-Player. |
| **`MPEGA_find_sync()`** | Sucht MPEG-Sync | Sucht zusätzlich auch **ADTS-AAC** und **AC-3 (`0x0B77`)**. | Bei sehr verrauschten Daten theoretisch leicht höhere Chance auf einen Zufalls-Sync; für normale Streams erwünscht. |
| **Seek (`MPEGA_seek`)** | Byte-Position / Frame | Bei Ogg-Opus und Ogg-Vorbis per **Ogg-Granule-Bisektion**; bei MP3/MP2/AAC/AC-3 per `bitrate * ms / 8`. | Bei VBR-Streams nicht immer millisekundengenau. |

---

## 4. Hardware- & Player-Kompatibilität

- **CPU-Voraussetzung:** Benötigt **Apollo 68080 + AMMX** (mindestens **Core 12900**). Auf 68020/030/040/060 ohne 68080/AMMX **nicht** lauffähig.
- **AmigaAMP v2.18 (2006):**
  - Funktioniert sauber mit MP3-Dateien und MP3-Live-Streams (`audio/mpeg`).
  - Lehnt `audio/aacp`-Streams und `.aac`-Dateien selbst ab, **bevor** es `mpega.library` aufruft (Player-Limitierung, kein Library-Bug).
- **Klang / Genauigkeit pro Codec (gemessen auf Apollo A6000):**
  - **MP3:** `12.63x` – `13.26x` Echtzeit (full 44.1 kHz HQ)
  - **MP2:** `34.37x` Echtzeit
  - **AAC / HE-AAC+:** `8.20x` Echtzeit
  - **Ogg Vorbis:** `7.46x` – `7.81x` Echtzeit (`47.61–48.25 dB` SNR vs. `libvorbisfile 1.3.7`, 16-bit AMMX + Per-Stage Scaling)
  - **Ogg Opus:** `3.09x` – `3.11x` Echtzeit (`53.54 dB` SNR)
  - **AC-3 2.0 / 5.1→2.0:** `9.50x` / `6.36x` Echtzeit

---

## 5. Bekannte offene Verbesserungen (falls von einem Player benötigt)

1. **`MPEGA_scale()`** tatsächlich auf die ausgegebenen PCM-Samples anwenden.
2. **Nicht-sticky `eof`** bzw. Unterscheidung `0`-Byte-Read vs. echtes EOF für Live-Streaming-Hooks.
3. **`freq_div` / `freq_max`**-Downsampling für Player, die eine niedrigere Ziel-Samplerate erzwingen.
4. **`VBR/Xing/Info`-Header-Auswertung** für exakte `ms_duration` und Seek bei VBR-MP3.
