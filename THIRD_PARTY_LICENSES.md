# Third-Party Licenses & Attribution

Because `mpega.library` statically links GPLv2-licensed components (**FAAD2** and **liba52**), distribution of the combined `mpega.library` binary is governed by the **GNU General Public License, version 2 (GPLv2)**. When distributing binaries publicly, the complete corresponding source code (including build scripts and all modifications) and these license notices must be provided.

---

## Included Third-Party Codecs

| Component | Purpose | License | Full License Text |
|---|---|---|---|
| **FAAD2** | AAC / HE-AAC+ (SBR) decoding | **GPLv2** | [LICENSES/COPYING.FAAD2-GPLv2](LICENSES/COPYING.FAAD2-GPLv2) |
| **liba52** | AC-3 (Dolby Digital) decoding | **GPLv2+** | [LICENSES/COPYING.liba52-GPLv2](LICENSES/COPYING.liba52-GPLv2) |
| **libopus** | Ogg Opus decoding | **BSD-3-Clause** | [LICENSES/COPYING.libopus-BSD3](LICENSES/COPYING.libopus-BSD3) |
| **Xiph Tremor (`libvorbisidec`)** | Integer-only Ogg Vorbis decoding | **BSD-Style** | [LICENSES/COPYING.Tremor-BSD](LICENSES/COPYING.Tremor-BSD) |

---

## API Header Notice

`mpeg_optimized/src/libraries/mpega.h` is a recreated API compatibility header defining the public `mpega.library` structures, constants, and error codes (not copied from the original Aminet `mpega_library.lha` archive).

## Trademark / Compatibility Note

`mpega.library` is an independent Apollo 68080/AMMX-accelerated drop-in replacement compatible with the `mpega.library` v2 API. It is not affiliated with or endorsed by the authors of the original `mpega.library` v2.4.
