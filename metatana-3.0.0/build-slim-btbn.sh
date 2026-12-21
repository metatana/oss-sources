#!/usr/bin/env bash
# MetaTana 3.0.0 slim static FFmpeg and FFprobe builder (inside pinned BtbN image).
#
# Runs inside the exact pinned BtbN prebuilt dependency image:
#   win64:      ghcr.io/btbn/ffmpeg-builds/win64-gpl-8.1@sha256:79ffe8aa0a517bb5a4fbeb718c798b88033b1d853e82b0e936ee4edd95a0f2be
#   winarm64:   ghcr.io/btbn/ffmpeg-builds/winarm64-gpl-8.1@sha256:d971707f2d695ab57314bd5107da8eeb4206ffdbc51a6a82a8fa55751ff1ed8d
#   linux64:    ghcr.io/btbn/ffmpeg-builds/linux64-gpl-8.1@sha256:1a82e5045a79cd997d54f6753c432068fec38f10255e7c4a6e938f268b4ae722
#   linuxarm64: ghcr.io/btbn/ffmpeg-builds/linuxarm64-gpl-8.1@sha256:44154241edbd83dba37e6f152de72277d34382bfe0b76863c0801a6ed9a38771
#
# Uses the exact same FFmpeg revision (n8.1.2-34-g9b6c8969e0, commit 9b6c8969e05b4f0b29f0f85cd501be6b3e582e6b)
# and a strict subset of the libraries already built in those images (omitting heavy unused encoders/shaders
# such as libshaderc, librsvg, librav1e, libsvtav1, libaom, libx265, libvvenc, libvmaf, libplacebo, libjxl,
# sdl2, openal, lv2, etc., while keeping all built-in decoders/demuxers/muxers/filters plus libx264, libdav1d,
# libbluray, libass/fonts, libopus/libvorbis/libmp3lame/libwebp, libsoxr, libzimg, libxml2, zlib, lzma, iconv,
# TLS, and hardware acceleration headers). DVD/decryption libraries stay disabled.
set -xeuo pipefail

TARGET="${TARGET:?TARGET must be win64, winarm64, linux64, or linuxarm64}"
FFMPEG_VERSION="${FFMPEG_VERSION:-n8.1.2-34-g9b6c8969e0}"
FFMPEG_COMMIT="${FFMPEG_COMMIT:-9b6c8969e05b4f0b29f0f85cd501be6b3e582e6b}"
EXTRA_VERSION="${EXTRA_VERSION:?EXTRA_VERSION required}"
HOST_UID="${HOST_UID:-0}"
HOST_GID="${HOST_GID:-0}"

cd /ffbuild
rm -rf ffmpeg prefix
mkdir -p ffmpeg
tar -xzf /source/ffmpeg-source.tar.gz -C ffmpeg --strip-components=1
cd ffmpeg
echo "$FFMPEG_VERSION" > VERSION
echo "$FFMPEG_COMMIT" > /ffbuild/commit.txt
echo "$FFMPEG_VERSION" > /ffbuild/version.txt
echo "${FF_CONFIGURE:-}" > /ffbuild/image-ff_configure.txt

COMMON_FLAGS=(
  --prefix=/ffbuild/prefix
  --pkg-config-flags=--static
  --pkg-config=pkg-config
  --enable-gpl
  --enable-version3
  --disable-debug
  --disable-doc
  --disable-ffplay
  --enable-iconv
  --enable-zlib
  --enable-lzma
  --enable-libxml2
  --enable-libx264
  --enable-libdav1d
  --enable-libbluray
  --enable-libass
  --enable-libfreetype
  --enable-libfribidi
  --enable-libharfbuzz
  --enable-fontconfig
  --enable-libopus
  --enable-libvorbis
  --enable-libmp3lame
  --enable-libwebp
  --enable-libsoxr
  --enable-libzimg
  --disable-libdvdread
  --disable-libdvdnav
  --disable-liboapv
)

case "$TARGET" in
  win64)
    TARGET_FLAGS=(
      --disable-w32threads
      --enable-pthreads
      --enable-schannel
      --enable-amf
      --enable-ffnvcodec
      --enable-vaapi
      --disable-libdrm
      --disable-libxcb
      --disable-xlib
      --disable-libpulse
    )
    EXTRA_LIBS="-lgomp"
    ;;
  winarm64)
    TARGET_FLAGS=(
      --disable-w32threads
      --enable-pthreads
      --enable-schannel
      --enable-amf
      --disable-ffnvcodec
      --enable-vaapi
      --disable-libdrm
      --disable-libxcb
      --disable-xlib
      --disable-libpulse
    )
    EXTRA_LIBS=""
    ;;
  linux64|linuxarm64)
    TARGET_FLAGS=(
      --enable-openssl
      --enable-amf
      --enable-ffnvcodec
      --enable-vaapi
      --enable-libdrm
      --disable-schannel
      --disable-libxcb
      --disable-xlib
      --disable-libpulse
    )
    EXTRA_LIBS="-lgomp -ldl"
    ;;
  *)
    echo "Unsupported TARGET: $TARGET" >&2
    exit 1
    ;;
esac

# Split FFBUILD_TARGET_FLAGS on whitespace (comes from BtbN image ENV).
read -r -a IMAGE_TARGET_FLAGS <<< "${FFBUILD_TARGET_FLAGS}"

./configure \
  "${IMAGE_TARGET_FLAGS[@]}" \
  "${COMMON_FLAGS[@]}" \
  "${TARGET_FLAGS[@]}" \
  --extra-cflags="" \
  --extra-cxxflags="" \
  --extra-libs="$EXTRA_LIBS" \
  --extra-ldflags="-pthread" \
  --extra-ldexeflags="" \
  --cc="$CC" \
  --cxx="$CXX" \
  --ar="$AR" \
  --ranlib="$RANLIB" \
  --nm="$NM" \
  --extra-version="$EXTRA_VERSION" || { tail -n 120 ffbuild/config.log; exit 1; }

grep -E "CONFIG_LIBDVD(READ|NAV)|CONFIG_DVDVIDEO|CONFIG_LIBBLURAY|CONFIG_BLURAY" \
  ffbuild/config.mak config_components.h 2>/dev/null > /ffbuild/dvd-config.txt || true

grep -q '^!CONFIG_LIBDVDREAD=yes$' ffbuild/config.mak
grep -q '^!CONFIG_LIBDVDNAV=yes$' ffbuild/config.mak
grep -q '^!CONFIG_DVDVIDEO_DEMUXER=yes$' ffbuild/config.mak
grep -q '^#define CONFIG_DVDVIDEO_DEMUXER 0$' config_components.h

# Record exact configure line from config.h
sed -n 's/^#define FFMPEG_CONFIGURATION "\(.*\)"$/\1/p' config.h > /ffbuild/configure-line.txt

make -j"$(nproc)"
make install
cp COPYING.GPLv3 /ffbuild/LICENSE.txt

chown -R "${HOST_UID}:${HOST_GID}" /ffbuild
