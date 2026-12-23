# Combined Drop-In mpega.library (MP3 / MP2 / AAC / Opus / Vorbis / AC-3) for Apollo 68080
ifeq ($(origin CC),default)
CC = /home/papa/Vampire_V4/ApolloCrossDev/Compilers/GCC-6.50-Dev/bin/m68k-amigaos-gcc
endif
ifeq ($(origin AS),default)
AS = /home/papa/Vampire_V4/ApolloCrossDev/Compilers/GCC-6.50-Dev/bin/vasmm68k_mot
endif

ASFLAGS = -Fhunk -m68080 -opt-speed

MP3_DIR    = mpeg_optimized
AAC_DIR    = third_party/aac_decoder
OPUS_DIR   = third_party/opus_decoder
AC3_DIR    = third_party/ac3_decoder
VORBIS_DIR = third_party/vorbis_decoder

LIB_CFLAGS = -O2 -m68020 -m68881 -ffast-math -fomit-frame-pointer -noixemul \
             -nostartfiles -fno-defer-pop -fno-builtin -DMPEGA_LIBRARY_BUILD \
             -DLIBA52_FIXED \
             -DBIG_ENDIAN=4321 -DLITTLE_ENDIAN=1234 -DBYTE_ORDER=BIG_ENDIAN \
             -I$(MP3_DIR)/src -I$(AAC_DIR)/faad2/include -I$(OPUS_DIR)/opus/include \
             -I$(AC3_DIR)/src -I$(AC3_DIR)/liba52/include -I$(AC3_DIR)/liba52/liba52 \
             -I$(VORBIS_DIR)/tremor -I$(VORBIS_DIR)/ogg_min

AAC_CFLAGS = -O2 -m68020 -fomit-frame-pointer -noixemul \
             -DFIXED_POINT -DLC_ONLY_DECODER \
             -I$(AAC_DIR)/faad2/include -I$(AAC_DIR)/faad2/libfaad \
             -DHAVE_INTTYPES_H=1 -DHAVE_MEMCPY=1 -DHAVE_MEMMOVE=1 \
             -DHAVE_STRING_H=1 -DHAVE_STRINGS_H=1 -DHAVE_STDLIB_H=1 \
             -DHAVE_STDINT_H=1 -DHAVE_SYS_STAT_H=1 -DHAVE_SYS_TYPES_H=1 \
             -DPACKAGE_VERSION=\"2.11.4\"

OPUS_CFLAGS = -O2 -m68020 -fomit-frame-pointer -noixemul \
              -DFIXED_POINT=1 -DOPUS_BUILD=1 -DUSE_ALLOCA=1 -DOPUS_DECODE_ONLY=1 \
              -Drestrict=__restrict \
              -I$(OPUS_DIR)/opus/include -I$(OPUS_DIR)/opus/celt \
              -I$(OPUS_DIR)/opus/silk -I$(OPUS_DIR)/opus/silk/fixed \
              -I$(OPUS_DIR)/opus/src

AC3_CFLAGS = -O2 -m68020 -fomit-frame-pointer -noixemul \
             -I$(AC3_DIR)/src -I$(AC3_DIR)/liba52/include -I$(AC3_DIR)/liba52/liba52 \
             -DLIBA52_FIXED -DUSE_AC3_MAC_IMDCT -DUSE_AC3_ASM_COEFF -DUSE_AC3_ASM_MISC

VORBIS_CFLAGS = -O2 -m68020 -m68881 -ffast-math -fomit-frame-pointer -noixemul \
                -DBIG_ENDIAN=4321 -DLITTLE_ENDIAN=1234 -DBYTE_ORDER=BIG_ENDIAN \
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

AAC_C_SRCS = $(wildcard $(AAC_DIR)/faad2/libfaad/*.c)
AAC_OBJS   = $(AAC_C_SRCS:.c=.o) \
             $(AAC_DIR)/src/aac_imdct_mac.o $(AAC_DIR)/src/aac_cfft_mac.o \
             $(AAC_DIR)/src/aac_pcm_asm.o $(AAC_DIR)/src/aac_huff_asm.o \
             $(AAC_DIR)/src/aac_cfft_ammx.o

OPUS_CELT_SRCS = $(filter-out $(OPUS_DIR)/opus/celt/opus_custom_demo.c,$(wildcard $(OPUS_DIR)/opus/celt/*.c))
OPUS_SILK_SRCS = $(wildcard $(OPUS_DIR)/opus/silk/*.c) $(wildcard $(OPUS_DIR)/opus/silk/fixed/*.c)
OPUS_MAIN_SRCS = $(OPUS_DIR)/opus/src/opus.c $(OPUS_DIR)/opus/src/opus_decoder.c \
                 $(OPUS_DIR)/opus/src/extensions.c $(OPUS_DIR)/opus/src/opus_multistream.c \
                 $(OPUS_DIR)/opus/src/opus_multistream_decoder.c $(OPUS_DIR)/opus/src/repacketizer.c \
                 $(OPUS_DIR)/opus/src/opus_projection_decoder.c $(OPUS_DIR)/opus/src/mapping_matrix.c
OPUS_C_SRCS    = $(OPUS_CELT_SRCS) $(OPUS_SILK_SRCS) $(OPUS_MAIN_SRCS)
OPUS_OBJS      = $(OPUS_C_SRCS:.c=.o) \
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

VORBIS_TREMOR_NAMES = mdct block window synthesis info floor1 floor0 res012 mapping0 registry codebook sharedbook
VORBIS_OBJS = $(addprefix $(VORBIS_DIR)/obj/,$(addsuffix .o,$(VORBIS_TREMOR_NAMES))) \
              $(VORBIS_DIR)/obj/ogg_bitwise.o \
              $(VORBIS_DIR)/obj/vorbis_window_asm.o \
              $(VORBIS_DIR)/obj/vorbis_imdct_ammx.o \
              $(VORBIS_DIR)/obj/vorbis_floor1_asm.o \
              $(VORBIS_DIR)/obj/vorbis_pcm_asm.o

COMBO_OBJS = src/mpega_combo_lib.lib.o src/lib_compat.lib.o

all: mpega.library mpega_test_client

# --- MP3 / MP2 / Combo rules ---
$(MP3_DIR)/src/%.lib.o: $(MP3_DIR)/src/%.c
	$(CC) $(LIB_CFLAGS) -c $< -o $@

$(MP3_DIR)/src/%.o: $(MP3_DIR)/src/%.s
	$(AS) $(ASFLAGS) $< -o $@

src/%.lib.o: src/%.c
	$(CC) $(LIB_CFLAGS) -c $< -o $@

# --- AAC (FAAD2) rules ---
$(AAC_DIR)/faad2/libfaad/cfft.o: $(AAC_DIR)/faad2/libfaad/cfft.c
	$(CC) $(AAC_CFLAGS) -DUSE_AMMX_IFFT -c $< -o $@

$(AAC_DIR)/faad2/libfaad/%.o: $(AAC_DIR)/faad2/libfaad/%.c
	$(CC) $(AAC_CFLAGS) -c $< -o $@

$(AAC_DIR)/src/%.o: $(AAC_DIR)/src/%.s
	$(AS) $(ASFLAGS) -o $@ $<

# --- Opus rules ---
$(OPUS_DIR)/opus/%.o: $(OPUS_DIR)/opus/%.c
	$(CC) $(OPUS_CFLAGS) -c $< -o $@

$(OPUS_DIR)/src/%.o: $(OPUS_DIR)/src/%.s
	$(AS) $(ASFLAGS) -o $@ $<

# --- AC-3 (liba52) rules ---
$(AC3_DIR)/liba52/liba52/%.amiga.o: $(AC3_DIR)/liba52/liba52/%.c $(AC3_DIR)/src/config.h
	$(CC) $(AC3_CFLAGS) -c $< -o $@

$(AC3_DIR)/src/%.o: $(AC3_DIR)/src/%.s
	$(AS) $(ASFLAGS) -o $@ $<

src/imdct.combo.o: $(AC3_DIR)/liba52/liba52/imdct.c
	$(CC) $(LIB_CFLAGS) -DUSE_AC3_MAC_IMDCT -DUSE_AC3_ASM_COEFF -DUSE_AC3_ASM_MISC -DUSE_AC3_AMMX_IFFT -c $< -o $@

# --- Vorbis (Tremor) rules ---
$(VORBIS_DIR)/obj/%.o: $(VORBIS_DIR)/tremor/%.c
	@mkdir -p $(VORBIS_DIR)/obj
	$(CC) $(VORBIS_CFLAGS) -c $< -o $@

$(VORBIS_DIR)/obj/ogg_bitwise.o: $(VORBIS_DIR)/ogg_min/ogg_bitwise.c
	@mkdir -p $(VORBIS_DIR)/obj
	$(CC) $(VORBIS_CFLAGS) -c $< -o $@

$(VORBIS_DIR)/obj/%.o: $(VORBIS_DIR)/src/%.s
	@mkdir -p $(VORBIS_DIR)/obj
	$(AS) $(ASFLAGS) $< -o $@

# --- Link targets ---
mpega.library: $(COMBO_OBJS) $(MP3_OBJS) $(AAC_OBJS) $(OPUS_OBJS) $(VORBIS_OBJS) $(AC3_OBJS)
	$(CC) $(LIB_CFLAGS) -o $@ $(COMBO_OBJS) $(MP3_OBJS) $(AAC_OBJS) $(OPUS_OBJS) $(VORBIS_OBJS) $(AC3_OBJS) -lm
	cp -f mpega.library mpega_Rudi.library

mpega_test_client: src/mpega_test_client.c
	$(CC) $(APP_CFLAGS) -o $@ $< -lm

mp3only: $(MP3_DIR)/src/mpega_lib.lib.o src/lib_compat.lib.o $(MP3_OBJS)
	$(CC) $(LIB_CFLAGS) -o mpega_mp3only.library $(MP3_DIR)/src/mpega_lib.lib.o src/lib_compat.lib.o $(MP3_OBJS) -lm

clean:
	rm -f $(COMBO_OBJS) $(MP3_OBJS) $(MP3_DIR)/src/mpega_lib.lib.o $(AAC_OBJS) $(OPUS_OBJS) $(AC3_OBJS) $(VORBIS_OBJS) \
	      mpega.library mpega_Rudi.library mpega_mp3only.library mpega_test_client
	rm -rf $(VORBIS_DIR)/obj
