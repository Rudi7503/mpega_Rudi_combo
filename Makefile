# Combined Drop-In mpega.library (MP3 / MP2 / AAC / Opus / Vorbis / AC-3) for Apollo 68080
CC = /home/papa/Vampire_V4/ApolloCrossDev/Compilers/GCC-6.50-Dev/bin/m68k-amigaos-gcc
AS = /home/papa/Vampire_V4/ApolloCrossDev/Compilers/GCC-6.50-Dev/bin/vasmm68k_mot

ASFLAGS = -Fhunk -m68080 -opt-speed

MP3_DIR  = mpeg_optimized
AAC_DIR  = ../aac_decoder
OPUS_DIR = ../opus_decoder
AC3_DIR    = ../ac3_decoder
VORBIS_DIR = ../vorbis_decoder

LIB_CFLAGS = -O2 -m68020 -m68881 -ffast-math -fomit-frame-pointer -noixemul \
             -nostartfiles -fno-defer-pop -fno-builtin -DMPEGA_LIBRARY_BUILD \
             -DLIBA52_FIXED \
             -DBIG_ENDIAN=4321 -DLITTLE_ENDIAN=1234 -DBYTE_ORDER=BIG_ENDIAN \
             -I$(MP3_DIR)/src -I$(AAC_DIR)/faad2/include -I$(OPUS_DIR)/opus/include \
             -I$(AC3_DIR)/src -I$(AC3_DIR)/liba52/include -I$(AC3_DIR)/liba52/liba52 \
             -I$(VORBIS_DIR)/tremor -I$(VORBIS_DIR)/ogg_min

APP_CFLAGS = -O2 -m68020 -fomit-frame-pointer -noixemul -I$(MP3_DIR)/src

MP3_OBJS = $(MP3_DIR)/src/mp3_reader.lib.o $(MP3_DIR)/src/mp2_decode.lib.o \
           $(MP3_DIR)/src/mp3_huffman.lib.o $(MP3_DIR)/src/mp3_huffman_dequant.lib.o \
           $(MP3_DIR)/src/mp3_huff_t1_10.lib.o $(MP3_DIR)/src/mp3_huff_t11_20.lib.o \
           $(MP3_DIR)/src/mp3_huff_t21_33.lib.o $(MP3_DIR)/src/mp3_pow43.lib.o \
           $(MP3_DIR)/src/mp3_pow43_q12.lib.o $(MP3_DIR)/src/mp3_synth.lib.o \
           $(MP3_DIR)/src/mp3_synth_ammx.o $(MP3_DIR)/src/mp3_imdct_mac.o \
           $(MP3_DIR)/src/mp3_imdct_ammx.o $(MP3_DIR)/src/mp3_dct32_mac.o \
           $(MP3_DIR)/src/mp3_dct32_ammx.o $(MP3_DIR)/src/mp3_huffman_asm.o \
           $(MP3_DIR)/src/mp3_dequant_asm.o

AAC_OBJS = $(filter-out $(AAC_DIR)/faad2/libfaad/cfft_hq.o,$(wildcard $(AAC_DIR)/faad2/libfaad/*.o)) \
           $(AAC_DIR)/src/aac_imdct_mac.o $(AAC_DIR)/src/aac_cfft_mac.o \
           $(AAC_DIR)/src/aac_pcm_asm.o $(AAC_DIR)/src/aac_huff_asm.o \
           $(AAC_DIR)/src/aac_cfft_ammx.o

OPUS_OBJS = $(wildcard $(OPUS_DIR)/opus/celt/*.o) \
            $(wildcard $(OPUS_DIR)/opus/silk/*.o) \
            $(wildcard $(OPUS_DIR)/opus/silk/fixed/*.o) \
            $(wildcard $(OPUS_DIR)/opus/src/*.o) \
            $(OPUS_DIR)/src/opus_dsp_mac.o $(OPUS_DIR)/src/opus_pvq_asm.o \
            $(OPUS_DIR)/src/opus_ec_asm.o $(OPUS_DIR)/src/opus_fft_ammx.o

AC3_OBJS = $(AC3_DIR)/liba52/liba52/bit_allocate.amiga.o \
           $(AC3_DIR)/liba52/liba52/bitstream.amiga.o \
           $(AC3_DIR)/liba52/liba52/cpu_accel.amiga.o \
           $(AC3_DIR)/liba52/liba52/cpu_state.amiga.o \
           $(AC3_DIR)/liba52/liba52/crc.amiga.o \
           $(AC3_DIR)/liba52/liba52/downmix.amiga.o \
           src/imdct.combo.o \
           $(AC3_DIR)/liba52/liba52/parse.amiga.o \
           $(AC3_DIR)/src/ac3_imdct_mac.o \
           $(AC3_DIR)/src/ac3_ifft_ammx.o \
           $(AC3_DIR)/src/ac3_coeff_asm.o \
           $(AC3_DIR)/src/ac3_misc_asm.o \
           $(AC3_DIR)/src/ac3_ba_exp_asm.o

VORBIS_OBJS = $(VORBIS_DIR)/obj/mdct.o $(VORBIS_DIR)/obj/block.o \
              $(VORBIS_DIR)/obj/window.o $(VORBIS_DIR)/obj/synthesis.o \
              $(VORBIS_DIR)/obj/info.o $(VORBIS_DIR)/obj/floor1.o \
              $(VORBIS_DIR)/obj/floor0.o $(VORBIS_DIR)/obj/res012.o \
              $(VORBIS_DIR)/obj/mapping0.o $(VORBIS_DIR)/obj/registry.o \
              $(VORBIS_DIR)/obj/codebook.o $(VORBIS_DIR)/obj/sharedbook.o \
              $(VORBIS_DIR)/obj/ogg_bitwise.o \
              $(VORBIS_DIR)/obj/vorbis_window_asm.o \
              $(VORBIS_DIR)/obj/vorbis_imdct_ammx.o \
              $(VORBIS_DIR)/obj/vorbis_floor1_asm.o \
              $(VORBIS_DIR)/obj/vorbis_pcm_asm.o

COMBO_OBJS = src/mpega_combo_lib.lib.o src/lib_compat.lib.o

all: mpega.library mpega_test_client

$(MP3_DIR)/src/%.lib.o: $(MP3_DIR)/src/%.c
	$(CC) $(LIB_CFLAGS) -c $< -o $@

$(MP3_DIR)/src/%.o: $(MP3_DIR)/src/%.s
	$(AS) $(ASFLAGS) $< -o $@

src/%.lib.o: src/%.c
	$(CC) $(LIB_CFLAGS) -c $< -o $@

src/imdct.combo.o: $(AC3_DIR)/liba52/liba52/imdct.c
	$(CC) $(LIB_CFLAGS) -DUSE_AC3_MAC_IMDCT -DUSE_AC3_ASM_COEFF -DUSE_AC3_ASM_MISC -DUSE_AC3_AMMX_IFFT -c $< -o $@

mpega.library: $(COMBO_OBJS) $(MP3_OBJS) $(AAC_OBJS) $(OPUS_OBJS) $(VORBIS_OBJS) $(AC3_OBJS)
	$(CC) $(LIB_CFLAGS) -o $@ $(COMBO_OBJS) $(MP3_OBJS) $(AAC_OBJS) $(OPUS_OBJS) $(VORBIS_OBJS) $(AC3_OBJS) -lm
	cp -f mpega.library mpega_Rudi.library

mpega_test_client: src/mpega_test_client.c
	$(CC) $(APP_CFLAGS) -o $@ $< -lm

mp3only: $(MP3_DIR)/src/mpega_lib.lib.o src/lib_compat.lib.o $(MP3_OBJS)
	$(CC) $(LIB_CFLAGS) -o mpega_mp3only.library $(MP3_DIR)/src/mpega_lib.lib.o src/lib_compat.lib.o $(MP3_OBJS) -lm

clean:
	rm -f $(COMBO_OBJS) mpega.library mpega_Rudi.library mpega_test_client
