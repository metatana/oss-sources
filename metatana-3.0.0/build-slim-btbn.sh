#!/usr/bin/env bash
# MetaTana 3.0.0 slim static FFmpeg and FFprobe builder (inside pinned BtbN image).
#
# Runs inside the exact pinned BtbN prebuilt dependency image:
#   win64:      ghcr.io/btbn/ffmpeg-builds/win64-gpl-8.1@sha256:58f8cf8ff5e054d5045e5e176f0165e9d8a90b6175dc27a130c60886f4764f61
#   winarm64:   ghcr.io/btbn/ffmpeg-builds/winarm64-gpl-8.1@sha256:4ed6397bbaa3f0166c67a2fff9b3d111a259c9cf6e936bf7f1a8d365bdcd9326
#   linux64:    ghcr.io/btbn/ffmpeg-builds/linux64-gpl-8.1@sha256:d41f2b9d5213776e1b97765ea02189a4b9c3642b1ad65653d45dc47f40b30cf5
#   linuxarm64: ghcr.io/btbn/ffmpeg-builds/linuxarm64-gpl-8.1@sha256:9da223f815ed7c5892f2e99fc55e096494c1a4c062f7a1c8427f80d12e7b9537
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

# Record exact configure line and pkg-config library versions
sed -n 's/^#define FFMPEG_CONFIGURATION "\(.*\)"$/\1/p' config.h > /ffbuild/configure-line.txt
for pkg in x264 dav1d libbluray libass freetype2 fribidi harfbuzz fontconfig opus vorbis libwebp soxr zimg libxml-2.0 zlib liblzma openssl libdrm libva; do
  if pkg-config --exists "$pkg" 2>/dev/null; then
    printf '%s=%s\n' "$pkg" "$(pkg-config --modversion "$pkg")"
  fi
done | sort > /ffbuild/pkg-config-versions.txt

make -j"$(nproc)"
make install
cp COPYING.GPLv3 /ffbuild/LICENSE.txt

chown -R "${HOST_UID}:${HOST_GID}" /ffbuild
