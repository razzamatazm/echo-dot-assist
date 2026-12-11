# Echo Dot 3rd gen refresh (crumpet), Fire OS NS65751: armv7, Android 7.1 bionic (API 24 NDK target), Amazon mixer + Pryon.
# Same audio stack as donut; SoC is MT8167 (armv7-only) vs donut's MT8516.
TARGET  := armv7a-linux-androideabi24
# Backends (src/hassmic/audio.h, wake.h) and the stock libraries they link against, from $(STOCK).
AUDIO   := src/hassmic/audio_mixer.c
WAKE    := src/hassmic/wake_pryon.c
LIBS    := libmixerAPI.so libpryon.so libopus.so libz.so

# Wi-Fi motion: no kernel module (KMOD) yet.  donut's is built for its 4.4.22 arm64 kernel and cannot load in
# crumpet's armv7 one (devices/crumpet/crumpet.md); without KMOD hassmic leaves the feature out.
