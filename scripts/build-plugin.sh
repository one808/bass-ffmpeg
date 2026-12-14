#!/usr/bin/env bash
# build-plugin.sh - compile and link bass-ffmpeg.dll (static FFmpeg, host=bass.dll).
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
CROSS=$PWD/sandbox/cross_compilers/mingw-w64-i686
TRIPLE=i686-w64-mingw32
PREFIX=$CROSS/$TRIPLE
CFLAGS_XP="-O2 -march=pentium3 -mtune=athlon-xp -mfpmath=sse -msse"

export PATH=$CROSS/bin:$PATH
mkdir -p build

# single source of truth for the version: the VERSION file at the repo root
VER=$(tr -d ' \n' < VERSION)
VERNUM=$(echo "$VER.0.0.0" | cut -d. -f1-4 | tr '.' ',')
echo "== building bass-ffmpeg $VER =="

echo "== generating version resource (VERSIONINFO) =="
sed -e "s/@VERSION@/$VER/g" -e "s/@VERSIONNUM@/$VERNUM/g" src/bass-ffmpeg.rc > build/bass-ffmpeg.rc
$TRIPLE-windres -O coff build/bass-ffmpeg.rc build/bass-ffmpeg-res.o

echo "== building bass.dll import library =="
$TRIPLE-dlltool -d bass-sdk/bass.def -l build/libbass.a -D bass.dll -k && $TRIPLE-nm build/libbass.a | grep -c BASS_GetVersion

echo "== compiling bass-ffmpeg.cpp =="
$TRIPLE-g++ $CFLAGS_XP -Os -fno-exceptions -fno-rtti \
	-Ibass-sdk -I"$PREFIX/include" \
	-c src/bass-ffmpeg.cpp -o build/bass-ffmpeg.o

echo "== linking bass-ffmpeg.dll (static FFmpeg) =="
# pkg-config resolves the FULL static dependency set (incl. Windows system libs).
# g++ driver + -static-libstdc++/-static-libgcc: no libstdc++-6.dll/libgcc_s DLL
# may be imported - everything except bass.dll (the host) goes into this DLL.
export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig"
export PKG_CONFIG_LIBDIR=
FFLIBS=$(pkg-config --static --libs libavformat libavcodec libswresample libavutil)
echo "link libs: $FFLIBS"
$TRIPLE-g++ -shared -o build/bass-ffmpeg.dll build/bass-ffmpeg.o build/bass-ffmpeg-res.o \
	-Wl,--kill-at -static-libstdc++ -static-libgcc \
	-Lbuild -lbass $FFLIBS \
	-lssp -latomic

# verify the exact export names (BASS looks for "BASSplugin"; users link the
# BASS_FFMPEG_* functions) - all must be UNDECORATED (--kill-at above),
# matching the lookup names generated from BASS_FFMPEG.DEF
OBJDUMP_OUT=$($TRIPLE-objdump -p build/bass-ffmpeg.dll)
for sym in BASSplugin BASS_FFMPEG_StreamCreateFile BASS_FFMPEG_StreamCreateURL BASS_FFMPEG_StreamCreateFileUser; do
	if ! grep -qw "$sym" <<<"$OBJDUMP_OUT"; then
		echo "ERROR: export '$sym' missing:"; sed -n '/Export Address Table/,/PE File Base Relocations/p' <<<"$OBJDUMP_OUT"; exit 1
	fi
done
if grep -E 'BASSplugin@|BASS_FFMPEG_Stream\w*@' <<<"$OBJDUMP_OUT"; then
	echo "ERROR: stdcall-decorated exports found (expected undecorated, check --kill-at)"; exit 1
fi
echo "export check: BASSplugin + BASS_FFMPEG_* OK"

echo "== generating import libraries =="
$TRIPLE-dlltool -d bass-sdk/BASS_FFMPEG.DEF -l build/BASS_FFMPEG.a -D bass-ffmpeg.dll -k
$TRIPLE-nm build/BASS_FFMPEG.a | grep -q 'BASS_FFMPEG_StreamCreateFile@28' \
	|| { echo "ERROR: expected stdcall symbols missing from BASS_FFMPEG.a"; exit 1; }
python3 scripts/gen-implib.py bass-sdk/BASS_FFMPEG.DEF build/BASS_FFMPEG.LIB bass-ffmpeg.dll
cp bass-sdk/BASS_FFMPEG.H bass-sdk/BASS_FFMPEG.DEF build/

# sanity: the VERSIONINFO resource must be embedded (binary UTF-16-aware check)
python3 - "$VER" build/bass-ffmpeg.dll << 'PYCHECK'
import sys
ver, path = sys.argv[1], sys.argv[2]
d = open(path, 'rb').read()
u16 = lambda s: s.encode('utf-16-le')
if u16('FileVersion') not in d:
    print('ERROR: VERSIONINFO resource missing'); sys.exit(1)
if u16(ver) not in d:
    print('ERROR: version string %r not found in VERSIONINFO' % ver); sys.exit(1)
print('versioninfo check:', ver, 'OK')
PYCHECK

$TRIPLE-strip --strip-unneeded build/bass-ffmpeg.dll
ls -la build/bass-ffmpeg.dll
echo "done."
